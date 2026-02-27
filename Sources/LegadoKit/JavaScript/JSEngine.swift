import Foundation
import CQuickJS

private typealias JSNativeFunction = @convention(c) (OpaquePointer?, JSValue, Int32, UnsafePointer<JSValue>?) -> JSValue

/// QuickJS JavaScript engine wrapper.
/// NOT thread-safe — callers must serialize access (e.g., via actor or serial queue).
public final class JSEngine: @unchecked Sendable {
    public let runtime: OpaquePointer
    public let context: OpaquePointer

    public init() {
        runtime = JS_NewRuntime()
        context = JS_NewContext(runtime)
        JS_SetMemoryLimit(runtime, 64 * 1024 * 1024)
        JS_SetMaxStackSize(runtime, 1024 * 1024)
        installNativeJavaBridge()
    }

    deinit {
        JS_FreeContext(context)
        JS_FreeRuntime(runtime)
    }

    // MARK: - Evaluate

    public func evaluate(_ script: String) throws -> Any? {
        let result = script.withCString { cStr in
            JS_Eval(context, cStr, script.utf8.count, "<eval>",
                    QJS_EVAL_TYPE_GLOBAL())
        }
        if JS_IsException(result) != 0 {
            let msg = getExceptionMessage()
            throw LegadoError.jsError(message: msg)
        }
        defer { JS_FreeValue(context, result) }
        return jsToSwift(result)
    }

    /// Evaluate with bindings set as global variables beforehand
    public func evaluate(_ script: String, bindings: [String: Any?]) throws -> Any? {
        for (key, value) in bindings {
            setGlobal(key, value: value)
        }
        return try evaluate(script)
    }

    // MARK: - Globals

    public func setGlobal(_ name: String, value: Any?) {
        let global = JS_GetGlobalObject(context)
        let jsVal = swiftToJS(value)
        name.withCString { _ = JS_SetPropertyStr(context, global, $0, jsVal) }
        JS_FreeValue(context, global)
    }

    public func getGlobal(_ name: String) -> Any? {
        let global = JS_GetGlobalObject(context)
        let val = name.withCString { JS_GetPropertyStr(context, global, $0) }
        JS_FreeValue(context, global)
        defer { JS_FreeValue(context, val) }
        return jsToSwift(val)
    }

    // MARK: - Register JS Object with Properties

    /// Create a JS object and set it as a global. Returns the JSValue (caller must NOT free it).
    @discardableResult
    public func createGlobalObject(_ name: String) -> JSValue {
        let obj = JS_NewObject(context)
        let global = JS_GetGlobalObject(context)
        // JS_SetPropertyStr takes ownership of obj
        let dup = JS_DupValue(context, obj)
        name.withCString { _ = JS_SetPropertyStr(context, global, $0, dup) }
        JS_FreeValue(context, global)
        return obj
    }

    /// Set a string property on a JS object
    public func setProperty(_ obj: JSValue, name: String, value: Any?) {
        let jsVal = swiftToJS(value)
        name.withCString { _ = JS_SetPropertyStr(context, obj, $0, jsVal) }
    }

    // MARK: - JSValue ↔ Swift Conversion

    public func jsToSwift(_ val: JSValue) -> Any? {
        JSEngine.convertToSwift(context, val)
    }

    public func swiftToJS(_ value: Any?) -> JSValue {
        JSEngine.convertToJS(context, value)
    }

    // MARK: - Static Conversion (for use in C callbacks)

    public static func convertToSwift(_ ctx: OpaquePointer, _ val: JSValue) -> Any? {
        if JS_IsString(val) != 0 {
            let cStr = JS_ToCString(ctx, val)
            defer { if let cStr = cStr { JS_FreeCString(ctx, cStr) } }
            return cStr.map { String(cString: $0) }
        }
        if JS_IsBool(val) != 0 {
            return JS_ToBool(ctx, val) != 0
        }
        if JS_IsNull(val) != 0 || JS_IsUndefined(val) != 0 {
            return nil
        }
        if JS_IsNumber(val) != 0 {
            var d: Double = 0
            JS_ToFloat64(ctx, &d, val)
            // Return Int for whole numbers
            if d == d.rounded(.towardZero) && abs(d) < Double(Int64.max) {
                return Int(d)
            }
            return d
        }
        if JS_IsArray(ctx, val) != 0 {
            var arr: [Any?] = []
            let lenVal = "length".withCString { JS_GetPropertyStr(ctx, val, $0) }
            var len: Int64 = 0
            JS_ToInt64(ctx, &len, lenVal)
            JS_FreeValue(ctx, lenVal)
            for i in 0..<Int(len) {
                let elem = JS_GetPropertyUint32(ctx, val, UInt32(i))
                arr.append(convertToSwift(ctx, elem))
                JS_FreeValue(ctx, elem)
            }
            return arr
        }
        if JS_IsObject(val) != 0 {
            var dict: [String: Any?] = [:]
            var pTab: UnsafeMutablePointer<JSPropertyEnum>?
            var pLen: UInt32 = 0
            let flags = QJS_GPN_STRING_MASK() | QJS_GPN_ENUM_ONLY()
            if JS_GetOwnPropertyNames(ctx, &pTab, &pLen, val, flags) == 0,
               let tab = pTab {
                for i in 0..<Int(pLen) {
                    let atom = tab[i].atom
                    let keyCStr = JS_AtomToCString(ctx, atom)
                    let key = keyCStr.map { String(cString: $0) } ?? ""
                    if let keyCStr = keyCStr { JS_FreeCString(ctx, keyCStr) }
                    let propVal = JS_GetPropertyInternal(ctx, val, atom, val, 0)
                    dict[key] = convertToSwift(ctx, propVal)
                    JS_FreeValue(ctx, propVal)
                    JS_FreeAtom(ctx, atom)
                }
                js_free(ctx, tab)
            }
            return dict
        }
        return nil
    }

    public static func convertToJS(_ ctx: OpaquePointer, _ value: Any?) -> JSValue {
        guard let value = value else { return QJS_NewNull() }
        switch value {
        case let s as String:
            return s.withCString { JS_NewString(ctx, $0) }
        case let b as Bool:
            return JS_NewBool(ctx, b ? 1 : 0)
        case let n as Int:
            return JS_NewInt64(ctx, Int64(n))
        case let n as Int64:
            return JS_NewInt64(ctx, n)
        case let n as Double:
            return JS_NewFloat64(ctx, n)
        case let arr as [Any?]:
            let jsArr = JS_NewArray(ctx)
            for (i, item) in arr.enumerated() {
                let jsItem = convertToJS(ctx, item)
                _ = JS_SetPropertyUint32(ctx, jsArr, UInt32(i), jsItem)
            }
            return jsArr
        case let arr as [Any]:
            let jsArr = JS_NewArray(ctx)
            for (i, item) in arr.enumerated() {
                let jsItem = convertToJS(ctx, item)
                _ = JS_SetPropertyUint32(ctx, jsArr, UInt32(i), jsItem)
            }
            return jsArr
        case let arr as NSArray:
            let jsArr = JS_NewArray(ctx)
            for (i, item) in arr.enumerated() {
                let jsItem = convertToJS(ctx, item)
                _ = JS_SetPropertyUint32(ctx, jsArr, UInt32(i), jsItem)
            }
            return jsArr
        case let dict as [String: Any?]:
            let jsObj = JS_NewObject(ctx)
            for (key, val) in dict {
                let jsVal = convertToJS(ctx, val)
                key.withCString { _ = JS_SetPropertyStr(ctx, jsObj, $0, jsVal) }
            }
            return jsObj
        case let dict as [String: Any]:
            let jsObj = JS_NewObject(ctx)
            for (key, val) in dict {
                let jsVal = convertToJS(ctx, val)
                key.withCString { _ = JS_SetPropertyStr(ctx, jsObj, $0, jsVal) }
            }
            return jsObj
        case let dict as [AnyHashable: Any]:
            let jsObj = JS_NewObject(ctx)
            for (key, val) in dict {
                let keyStr = String(describing: key)
                let jsVal = convertToJS(ctx, val)
                keyStr.withCString { _ = JS_SetPropertyStr(ctx, jsObj, $0, jsVal) }
            }
            return jsObj
        case let dict as NSDictionary:
            let jsObj = JS_NewObject(ctx)
            for (rawKey, val) in dict {
                let keyStr = String(describing: rawKey)
                let jsVal = convertToJS(ctx, val)
                keyStr.withCString { _ = JS_SetPropertyStr(ctx, jsObj, $0, jsVal) }
            }
            return jsObj
        default:
            let str = String(describing: value)
            return str.withCString { JS_NewString(ctx, $0) }
        }
    }

    // MARK: - Helpers

    private func getExceptionMessage() -> String {
        let exception = JS_GetException(context)
        defer { JS_FreeValue(context, exception) }
        let cStr = JS_ToCString(context, exception)
        defer { if let cStr = cStr { JS_FreeCString(context, cStr) } }
        var msg = cStr.map { String(cString: $0) } ?? "Unknown JS error"
        // Try to get stack trace
        let stack = "stack".withCString { JS_GetPropertyStr(context, exception, $0) }
        if JS_IsString(stack) != 0 {
            let stackCStr = JS_ToCString(context, stack)
            if let stackCStr = stackCStr {
                msg += "\n" + String(cString: stackCStr)
                JS_FreeCString(context, stackCStr)
            }
        }
        JS_FreeValue(context, stack)
        return msg
    }

    private func installNativeJavaBridge() {
        let global = JS_GetGlobalObject(context)
        var javaObj = "java".withCString { JS_GetPropertyStr(context, global, $0) }
        if JS_IsObject(javaObj) == 0 {
            JS_FreeValue(context, javaObj)
            javaObj = JS_NewObject(context)
            let dup = JS_DupValue(context, javaObj)
            "java".withCString { _ = JS_SetPropertyStr(context, global, $0, dup) }
        }

        let ajaxCallback: JSNativeFunction = legado_js_java_ajax
        let ajaxFuncPtr = unsafeBitCast(ajaxCallback, to: UnsafeMutableRawPointer.self)
        let ajaxName = ("ajax" as NSString).utf8String
        let ajaxFn = QJS_NewCFunctionRaw(context, ajaxFuncPtr, ajaxName, 1)
        "ajax".withCString { _ = JS_SetPropertyStr(context, javaObj, $0, ajaxFn) }

        let connectCallback: JSNativeFunction = legado_js_java_connect
        let connectFuncPtr = unsafeBitCast(connectCallback, to: UnsafeMutableRawPointer.self)
        let connectName = ("connect" as NSString).utf8String
        let connectFn = QJS_NewCFunctionRaw(context, connectFuncPtr, connectName, 2)
        "connect".withCString { _ = JS_SetPropertyStr(context, javaObj, $0, connectFn) }

        JS_FreeValue(context, javaObj)
        JS_FreeValue(context, global)
    }
}

@_cdecl("legado_js_java_ajax")
private func legado_js_java_ajax(_ ctx: OpaquePointer?,
                                 _ thisVal: JSValue,
                                 _ argc: Int32,
                                 _ argv: UnsafePointer<JSValue>?) -> JSValue {
    guard let ctx else { return QJS_NewNull() }
    let urlArg = legado_get_arg(argc: argc, argv: argv, index: 0).flatMap { JSEngine.convertToSwift(ctx, $0) }
    let request = legado_parse_request(ctx: ctx, urlArg: urlArg, headerArg: nil)
    guard let request, !request.url.isEmpty else { return JSEngine.convertToJS(ctx, "") }
    let result = legado_sync_request(request: request)
    if let body = result.response?.body {
        return JSEngine.convertToJS(ctx, body)
    }
    return JSEngine.convertToJS(ctx, result.error ?? "")
}

@_cdecl("legado_js_java_connect")
private func legado_js_java_connect(_ ctx: OpaquePointer?,
                                    _ thisVal: JSValue,
                                    _ argc: Int32,
                                    _ argv: UnsafePointer<JSValue>?) -> JSValue {
    guard let ctx else { return QJS_NewNull() }
    let urlArg = legado_get_arg(argc: argc, argv: argv, index: 0).flatMap { JSEngine.convertToSwift(ctx, $0) }
    let headerArg = legado_get_arg(argc: argc, argv: argv, index: 1).flatMap { JSEngine.convertToSwift(ctx, $0) }
    let request = legado_parse_request(ctx: ctx, urlArg: urlArg, headerArg: headerArg)
    guard let request, !request.url.isEmpty else {
        return JSEngine.convertToJS(ctx, ["body": "", "url": "", "code": -1] as [String: Any?])
    }
    let result = legado_sync_request(request: request)
    guard let response = result.response else {
        return JSEngine.convertToJS(ctx, [
            "body": result.error ?? "",
            "url": request.url,
            "code": -1,
        ] as [String: Any?])
    }

    let map: [String: Any?] = [
        "body": response.body,
        "url": response.url,
        "code": response.statusCode,
        "headers": response.headers,
    ]
    return JSEngine.convertToJS(ctx, map)
}

private func legado_get_arg(argc: Int32,
                            argv: UnsafePointer<JSValue>?,
                            index: Int) -> JSValue? {
    guard argc > index, let argv else { return nil }
    return argv[index]
}

private struct LegacyJSRequest {
    var url: String
    var method: String
    var headers: [String: String]
    var body: String?
    var type: String?
}

private struct LegacyRequestResult {
    var response: StrResponse?
    var error: String?
}

private func legado_parse_request(ctx: OpaquePointer, urlArg: Any?, headerArg: Any?) -> LegacyJSRequest? {
    let normalized = legado_normalize_url_arg(urlArg)
    var urlText = normalized.url
    var optionPayload: Any? = normalized.options

    if let embedded = legado_split_embedded_options(urlText) {
        urlText = embedded.url
        optionPayload = optionPayload ?? embedded.options
    }

    var request = LegacyJSRequest(
        url: urlText,
        method: "GET",
        headers: [:],
        body: nil,
        type: nil
    )

    if let options = legado_normalize_options(optionPayload) {
        if let method = options["method"]?.flatMap(legado_as_string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !method.isEmpty {
            request.method = method.uppercased()
        }
        if let type = options["type"]?.flatMap(legado_as_string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !type.isEmpty {
            request.type = type
        }
        if let headersValue = options["headers"] {
            request.headers.merge(legado_parse_header_map(headersValue)) { _, new in new }
        }
        if let bodyValue = options["body"] {
            request.body = legado_body_string(bodyValue)
            if request.method == "GET", request.body?.isEmpty == false {
                request.method = "POST"
            }
        }
    }

    if let headerArg {
        request.headers.merge(legado_parse_header_map(headerArg)) { _, new in new }
    }

    if let sourceKey = legado_get_global_string(ctx: ctx, name: "__swift_source_key"),
       !sourceKey.isEmpty {
        let loginHeaders = SourceRuntimeAPI.getLoginHeaderMap(sourceKey: sourceKey)
        request.headers.merge(loginHeaders) { _, new in new }
        if request.headers["Cookie"] == nil, request.headers["cookie"] == nil {
            let state = SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey)
            if let cookie = legado_resolve_cookie(for: request.url, from: state.cookieMap), !cookie.isEmpty {
                request.headers["Cookie"] = cookie
            }
        }
    }

    return request
}

private func legado_normalize_url_arg(_ value: Any?) -> (url: String, options: Any?) {
    if let list = value as? [Any?] {
        let url = list.first.flatMap(legado_as_string) ?? ""
        let options = list.count > 1 ? list[1] : nil
        return (url, options)
    }
    return (legado_as_string(value) ?? "", nil)
}

private func legado_split_embedded_options(_ value: String) -> (url: String, options: Any?)? {
    guard let comma = value.range(of: ",{") else { return nil }
    let url = String(value[..<comma.lowerBound])
    let optionText = String(value[comma.lowerBound...].dropFirst())
    guard let data = optionText.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: data) else {
        return (url, nil)
    }
    return (url, json)
}

private func legado_normalize_options(_ value: Any?) -> [String: Any?]? {
    if let map = value as? [String: Any?] {
        return map
    }
    if let map = value as? [String: Any] {
        return map.mapValues { Optional($0) }
    }
    if let text = legado_as_string(value),
       let data = text.data(using: .utf8),
       let map = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
        return map.mapValues { Optional($0) }
    }
    return nil
}

private func legado_parse_header_map(_ value: Any?) -> [String: String] {
    if let map = value as? [String: String] {
        return map
    }
    if let map = value as? [String: Any?] {
        var result: [String: String] = [:]
        for (k, v) in map {
            if let text = legado_as_string(v) {
                result[k] = text
            }
        }
        return result
    }
    if let map = value as? [String: Any] {
        var result: [String: String] = [:]
        for (k, v) in map {
            if let text = legado_as_string(v) {
                result[k] = text
            }
        }
        return result
    }
    if let text = legado_as_string(value),
       let data = text.data(using: .utf8),
       let map = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
        return map.reduce(into: [:]) { partial, pair in
            partial[pair.key] = legado_as_string(pair.value) ?? ""
        }
    }
    return [:]
}

private func legado_body_string(_ value: Any?) -> String? {
    if let text = legado_as_string(value) {
        return text
    }
    guard let value else { return nil }
    if let data = try? JSONSerialization.data(withJSONObject: legado_strip_nil(value)),
       let text = String(data: data, encoding: .utf8) {
        return text
    }
    return String(describing: value)
}

private func legado_strip_nil(_ value: Any) -> Any {
    if let map = value as? [String: Any?] {
        let cleaned: [String: Any] = map.compactMapValues { item in
            guard let item else { return nil }
            return legado_strip_nil(item)
        }
        return cleaned
    }
    if let list = value as? [Any?] {
        let cleaned: [Any] = list.compactMap { item in
            guard let item else { return nil }
            return legado_strip_nil(item)
        }
        return cleaned
    }
    return value
}

private func legado_as_string(_ value: Any?) -> String? {
    guard let value else { return nil }
    if let text = value as? String {
        return text
    }
    if value is NSNull {
        return nil
    }
    return String(describing: value)
}

private func legado_get_global_string(ctx: OpaquePointer, name: String) -> String? {
    let global = JS_GetGlobalObject(ctx)
    let value = name.withCString { JS_GetPropertyStr(ctx, global, $0) }
    JS_FreeValue(ctx, global)
    defer { JS_FreeValue(ctx, value) }
    guard JS_IsString(value) != 0 else { return nil }
    let cStr = JS_ToCString(ctx, value)
    defer { if let cStr { JS_FreeCString(ctx, cStr) } }
    guard let cStr else { return nil }
    return String(cString: cStr)
}

private func legado_sync_request(request: LegacyJSRequest) -> LegacyRequestResult {
    if request.url.hasPrefix("data:") {
        let data = legado_decode_data_url(request.url)
        let body: String
        if request.type?.isEmpty == false {
            body = data.map { String(format: "%02x", $0) }.joined()
        } else {
            body = String(data: data, encoding: .utf8) ?? ""
        }
        return LegacyRequestResult(
            response: StrResponse(url: request.url, body: body, headers: [:], statusCode: 200),
            error: nil
        )
    }

    nonisolated(unsafe) var response: StrResponse?
    nonisolated(unsafe) var message: String?
    let sem = DispatchSemaphore(value: 0)
    Task {
        defer { sem.signal() }
        do {
            if request.method == "POST" {
                let contentType = legado_content_type(headers: request.headers, body: request.body)
                response = try await URLSessionHTTPClient.shared.post(
                    url: request.url,
                    headers: request.headers,
                    body: request.body,
                    contentType: contentType
                )
            } else {
                response = try await URLSessionHTTPClient.shared.get(url: request.url, headers: request.headers)
            }
        } catch {
            message = String(describing: error)
        }
    }
    sem.wait()
    return LegacyRequestResult(response: response, error: message)
}

private func legado_content_type(headers: [String: String], body: String?) -> String? {
    if let raw = headers.first(where: { $0.key.lowercased() == "content-type" })?.value,
       !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return raw
    }
    guard let body else { return nil }
    let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
        return "application/json; charset=utf-8"
    }
    if trimmed.hasPrefix("<?xml") {
        return "application/xml; charset=utf-8"
    }
    return "application/x-www-form-urlencoded"
}

private func legado_decode_data_url(_ dataURL: String) -> Data {
    guard let commaIndex = dataURL.firstIndex(of: ",") else { return Data() }
    let meta = String(dataURL[..<commaIndex]).lowercased()
    var payload = String(dataURL[dataURL.index(after: commaIndex)...])
    if let optionsIndex = payload.range(of: ",{") {
        payload = String(payload[..<optionsIndex.lowerBound])
    }
    if meta.contains(";base64"),
       let data = Data(base64Encoded: payload) {
        return data
    }
    let decoded = payload.removingPercentEncoding ?? payload
    return decoded.data(using: .utf8) ?? Data()
}

private func legado_resolve_cookie(for requestURL: String, from cookieMap: [String: String]) -> String? {
    if let exact = cookieMap[requestURL], !exact.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return exact
    }
    guard let url = URL(string: requestURL), let host = url.host else { return nil }
    let hostLower = host.lowercased()
    if let exactHost = cookieMap[hostLower], !exactHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return exactHost
    }
    for (key, value) in cookieMap {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
        if let keyURL = URL(string: key), let keyHost = keyURL.host,
           keyHost.lowercased() == hostLower {
            return value
        }
        if key.lowercased() == hostLower {
            return value
        }
    }
    return nil
}
