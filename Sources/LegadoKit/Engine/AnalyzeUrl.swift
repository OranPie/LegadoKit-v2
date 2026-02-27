import Foundation

/// Port of Legado's AnalyzeUrl — builds HTTP requests from URL rule strings
/// with variable substitution, JS execution, and option parsing.
public final class AnalyzeUrl {

    // MARK: - Properties

    public var ruleUrl: String = ""
    public var url: String = ""
    public var body: String?
    public var method: String = "GET"
    public var headerMap: [String: String] = [:]
    public var charset: String?
    public var retry: Int = 0
    public var type: String?
    public var useWebView: Bool = false
    public var webJs: String?
    public var readTimeout: Int?
    public var callTimeout: Int?
    public private(set) var optionDecodeFailed: Bool = false
    public private(set) var unsupportedOptionKeys: [String] = []

    private var baseUrl: String
    private var source: (any BaseSourceProtocol)?
    private var ruleData: (any RuleDataProtocol)?
    private var page: Int?
    private var key: String?
    private var jsEngine: JSEngine?
    private var jsBridgePrepared: Bool = false
    private var jsLibPrepared: Bool = false

    // Patterns
    private static let pagePattern = try! NSRegularExpression(pattern: "<(.*?)>")
    private static let jsPattern = try! NSRegularExpression(
        pattern: "<js>([\\s\\S]*?)</js>|@js:([\\s\\S]*)",
        options: .caseInsensitive
    )
    private static let evalPattern = try! NSRegularExpression(pattern: "\\{\\{([\\s\\S]*?)\\}\\}")
    private static let supportedOptionKeys: Set<String> = [
        "method", "charset", "headers", "body", "retry", "type", "webView", "webJs", "js", "readTimeout", "callTimeout",
    ]

    private struct AnalyzeUrlOptions: Decodable {
        var method: String?
        var charset: String?
        var headersMap: [String: String]?
        var headersString: String?
        var bodyString: String?
        var bodyAny: AnyCodable?
        var retry: Int?
        var type: String?
        var webView: Bool?
        var webJs: String?
        var js: String?
        var readTimeout: Int?
        var callTimeout: Int?

        enum CodingKeys: String, CodingKey {
            case method, charset, headers, body, retry, type, webView, webJs, js, readTimeout, callTimeout
        }

        init(method: String? = nil,
             charset: String? = nil,
             headersMap: [String: String]? = nil,
             headersString: String? = nil,
             bodyString: String? = nil,
             bodyAny: AnyCodable? = nil,
             retry: Int? = nil,
             type: String? = nil,
             webView: Bool? = nil,
             webJs: String? = nil,
             js: String? = nil,
             readTimeout: Int? = nil,
             callTimeout: Int? = nil) {
            self.method = method
            self.charset = charset
            self.headersMap = headersMap
            self.headersString = headersString
            self.bodyString = bodyString
            self.bodyAny = bodyAny
            self.retry = retry
            self.type = type
            self.webView = webView
            self.webJs = webJs
            self.js = js
            self.readTimeout = readTimeout
            self.callTimeout = callTimeout
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            method = try? c.decode(String.self, forKey: .method)
            charset = try? c.decode(String.self, forKey: .charset)
            headersMap = try? c.decode([String: String].self, forKey: .headers)
            headersString = try? c.decode(String.self, forKey: .headers)
            bodyString = try? c.decode(String.self, forKey: .body)
            bodyAny = try? c.decode(AnyCodable.self, forKey: .body)
            retry = try? c.decode(Int.self, forKey: .retry)
            type = try? c.decode(String.self, forKey: .type)
            webView = try? c.decode(Bool.self, forKey: .webView)
            webJs = try? c.decode(String.self, forKey: .webJs)
            js = try? c.decode(String.self, forKey: .js)
            readTimeout = try? c.decode(Int.self, forKey: .readTimeout)
            callTimeout = try? c.decode(Int.self, forKey: .callTimeout)
        }
    }

    // MARK: - Init

    public init(
        ruleUrl: String,
        key: String? = nil,
        page: Int? = nil,
        headerMapF: [String: String]? = nil,
        baseUrl: String? = nil,
        source: (any BaseSourceProtocol)? = nil,
        ruleData: (any RuleDataProtocol)? = nil
    ) {
        self.ruleUrl = ruleUrl
        self.baseUrl = baseUrl ?? ""
        self.source = source
        self.ruleData = ruleData
        self.page = page
        self.key = key

        // Get headers from source
        if let headerMapF = headerMapF {
            self.headerMap = headerMapF
        } else if let source = source {
            self.headerMap = HeaderRuleResolver.resolve(header: source.header, source: source)
            if let loginHeaders = Self.loginHeaderMap(from: source) {
                self.headerMap.merge(loginHeaders) { _, new in new }
            }
        }

        initUrl()
    }

    private static func loginHeaderMap(from source: any BaseSourceProtocol) -> [String: String]? {
        let sourceKey = source.getKey()
        guard !sourceKey.isEmpty else { return nil }
        let map = SourceRuntimeAPI.getLoginHeaderMap(sourceKey: sourceKey)
        return map.isEmpty ? nil : map
    }

    // MARK: - Init URL (3 phases)

    private func initUrl() {
        var urlStr = ruleUrl

        // Phase 1: Execute JS blocks in URL
        urlStr = analyzeJs(urlStr)

        // Phase 2: Replace {{}} and <page> patterns
        urlStr = replaceKeyPageJs(urlStr)

        // Phase 3: Parse URL and options
        analyzeUrl(urlStr)
    }

    /// Phase 1: Execute @js: and <js>...</js> blocks
    private func analyzeJs(_ ruleUrl: String) -> String {
        let nsStr = ruleUrl as NSString
        let range = NSRange(location: 0, length: nsStr.length)
        let matches = Self.jsPattern.matches(in: ruleUrl, range: range)

        guard !matches.isEmpty else { return ruleUrl }

        var start = 0
        var accumulated = ""

        for match in matches {
            if match.range.location > start {
                let before = nsStr.substring(with: NSRange(location: start, length: match.range.location - start))
                accumulated += before.replacingOccurrences(of: "@result", with: accumulated)
            }
            let jsContent: String
            if match.range(at: 2).location != NSNotFound {
                jsContent = nsStr.substring(with: match.range(at: 2))
            } else {
                jsContent = nsStr.substring(with: match.range(at: 1))
            }
            if let jsResult = evalJS(jsContent, result: accumulated) {
                accumulated = String(describing: jsResult)
            }
            start = match.range.location + match.range.length
        }

        if nsStr.length > start {
            let remaining = nsStr.substring(from: start)
            accumulated += remaining.replacingOccurrences(of: "@result", with: accumulated)
        }

        return accumulated.isEmpty ? ruleUrl : accumulated
    }

    /// Phase 2: Replace {{expression}} and <item1,item2> page patterns
    private func replaceKeyPageJs(_ urlStr: String) -> String {
        var result = urlStr

        // Replace {{expression}} with JS evaluation results
        let nsStr = result as NSString
        let range = NSRange(location: 0, length: nsStr.length)
        let evalMatches = Self.evalPattern.matches(in: result, range: range)

        if !evalMatches.isEmpty {
            let mutable = NSMutableString(string: result)
            for match in evalMatches.reversed() {
                let exprRange = match.range(at: 1)
                let expr = nsStr.substring(with: exprRange)
                var replacement = ""
                if let jsResult = evalJS(expr, result: result) {
                    if let d = jsResult as? Double, d == d.rounded(.towardZero) {
                        replacement = String(Int(d))
                    } else {
                        replacement = String(describing: jsResult)
                    }
                }
                mutable.replaceCharacters(in: match.range, with: replacement)
            }
            result = mutable as String
        }

        // Replace <item1,item2,item3> with page-indexed selection
        let nsResult = result as NSString
        let pageRange = NSRange(location: 0, length: nsResult.length)
        let pageMatches = Self.pagePattern.matches(in: result, range: pageRange)

        if !pageMatches.isEmpty {
            let mutable = NSMutableString(string: result)
            for match in pageMatches.reversed() {
                let innerRange = match.range(at: 1)
                let inner = nsResult.substring(with: innerRange)
                let items = inner.components(separatedBy: ",")
                let pageIndex = (page ?? 1) - 1
                let selected: String
                if pageIndex < items.count {
                    selected = items[pageIndex]
                } else {
                    selected = items.last ?? ""
                }
                mutable.replaceCharacters(in: match.range, with: selected)
            }
            result = mutable as String
        }

        return result
    }

    /// Phase 3: Parse URL and JSON options
    private func analyzeUrl(_ urlStr: String) {
        var urlPart = urlStr
        var optionStr: String?

        // Split at first `,{` to separate URL from options
        if let commaIdx = urlStr.range(of: ",{") {
            urlPart = String(urlStr[..<commaIdx.lowerBound])
            optionStr = String(urlStr[commaIdx.lowerBound...].dropFirst()) // drop the comma
        }

        // Resolve to absolute URL
        if !urlPart.hasPrefix("http://") && !urlPart.hasPrefix("https://") && !urlPart.hasPrefix("data:") {
            if let base = URL(string: baseUrl), let resolved = URL(string: urlPart, relativeTo: base) {
                urlPart = resolved.absoluteString
            }
        }

        self.url = urlPart

        // Parse JSON options
        guard let optionStr = optionStr,
              let optionData = optionStr.data(using: .utf8)
        else { return }
        let options = parseOptions(optionData)

        if let m = options.method {
            self.method = m.uppercased()
        }
        if let c = options.charset {
            self.charset = c
        }
        if let h = options.headersMap {
            self.headerMap.merge(h) { _, new in new }
        } else if let h = options.headersString,
                  let hData = h.data(using: .utf8),
                  let hMap = try? JSONSerialization.jsonObject(with: hData) as? [String: String] {
            self.headerMap.merge(hMap) { _, new in new }
        }
        if let b = options.bodyString {
            self.body = b
            if self.method == "GET" { self.method = "POST" }
        } else if let b = options.bodyAny?.value {
            if let data = try? JSONSerialization.data(withJSONObject: b),
               let str = String(data: data, encoding: .utf8) {
                self.body = str
                if self.method == "GET" { self.method = "POST" }
            }
        }
        if let r = options.retry {
            self.retry = r
        }
        if let t = options.type {
            self.type = t
        }
        if let wv = options.webView {
            self.useWebView = wv
        }
        if let wj = options.webJs {
            self.webJs = wj
        }
        if let rt = options.readTimeout {
            self.readTimeout = rt
        }
        if let ct = options.callTimeout {
            self.callTimeout = ct
        }
        if let js = options.js {
            // Evaluate JS for final URL modification
            if let jsResult = evalJS(js, result: url) {
                self.url = String(describing: jsResult)
            }
        }
    }

    // MARK: - Execute Request

    public func getStrResponse(httpClient: HTTPClientProtocol = URLSessionHTTPClient.shared) async throws -> StrResponse {
        var response: StrResponse
        var lastError: Error?
        let normalized = normalizeRequest()
        let requestHeaders = mergedHeaders(for: normalized.url)
        if normalized.url.hasPrefix("data:") {
            let dataBody = decodeDataURLData(normalized.url)
            let responseBody: String
            if type != nil {
                responseBody = hexString(dataBody)
            } else {
                responseBody = String(data: dataBody, encoding: .utf8) ?? ""
            }
            return StrResponse(
                url: normalized.url,
                body: responseBody,
                headers: [:],
                statusCode: 200
            )
        }

        for attempt in 0...retry {
            do {
                if method == "POST" {
                    let contentType: String?
                    if let body = normalized.body {
                        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
                            contentType = "application/json; charset=utf-8"
                        } else if trimmed.hasPrefix("<?xml") {
                            contentType = "application/xml; charset=utf-8"
                        } else {
                            contentType = "application/x-www-form-urlencoded"
                        }
                    } else {
                        contentType = nil
                    }
                    response = try await httpClient.post(url: normalized.url, headers: requestHeaders,
                                                         body: normalized.body, contentType: contentType)
                } else {
                    response = try await httpClient.get(url: normalized.url, headers: requestHeaders)
                }
                persistResponseCookies(response, requestURL: normalized.url)
                return response
            } catch {
                lastError = error
                if attempt < retry {
                    try await Task.sleep(nanoseconds: 500_000_000) // 0.5s between retries
                }
            }
        }
        throw lastError ?? LegadoError.networkError(underlying: URLError(.unknown))
    }

    // MARK: - JS Evaluation

    private func evalJS(_ jsStr: String, result: Any?) -> Any? {
        let engine = getJSEngine()
        JSRuntimeBridge.prepareEngine(engine, source: source, bindings: [
            "baseUrl": baseUrl,
            "page": page,
            "key": key,
            "result": result,
        ], loadScripts: false, exposeBook: ruleData != nil)
        prepareJSLibIfNeeded()
        let preparedScript = prepareLegacyGlobalsIfNeeded(jsStr)
        var value: Any?
        do {
            value = try engine.evaluate(preparedScript)
        } catch {
            if let patched = patchScriptForReferenceError(preparedScript, error: error) {
                value = try? engine.evaluate(patched)
            }
        }
        if value == nil {
            if let contentURL = engine.getGlobal("content_url") as? String,
               !contentURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                JSRuntimeBridge.persistState(engine, source: source)
                return contentURL
            }
            if let resultValue = engine.getGlobal("result"),
               resultValue is String || resultValue is NSNumber {
                JSRuntimeBridge.persistState(engine, source: source)
                return resultValue
            }
        }
        JSRuntimeBridge.persistState(engine, source: source)
        return value
    }

    private func prepareLegacyGlobalsIfNeeded(_ script: String) -> String {
        script
    }

    private func patchScriptForReferenceError(_ script: String, error: Error) -> String? {
        let message: String
        if case let LegadoError.jsError(msg) = error {
            message = msg
        } else {
            message = error.localizedDescription
        }
        guard let name = undefinedIdentifier(in: message) else { return nil }
        return """
        (() => {
        var \(name) = globalThis.\(name);
        \(script)
        globalThis.\(name) = (typeof \(name) === 'undefined') ? globalThis.\(name) : \(name);
        return (typeof \(name) === 'undefined') ? undefined : \(name);
        })()
        """
    }

    private func undefinedIdentifier(in message: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: "([A-Za-z_][A-Za-z0-9_]*) is not defined") else {
            return nil
        }
        let ns = message as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: message, range: range), match.numberOfRanges > 1 else {
            return nil
        }
        return ns.substring(with: match.range(at: 1))
    }

    private func getJSEngine() -> JSEngine {
        if let engine = jsEngine { return engine }
        let engine = JSEngine()
        jsEngine = engine
        return engine
    }

    private func prepareJSLibIfNeeded() {
        prepareJSBridgeIfNeeded()
        guard !jsLibPrepared else { return }
        jsLibPrepared = true
    }

    private func prepareJSBridgeIfNeeded() {
        guard !jsBridgePrepared else { return }
        jsBridgePrepared = true
        let engine = getJSEngine()
        JSRuntimeBridge.prepareEngine(engine, source: source, bindings: [:], exposeBook: ruleData != nil)
    }

    private func parseOptions(_ data: Data) -> AnalyzeUrlOptions {
        optionDecodeFailed = false
        unsupportedOptionKeys = []

        if let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            unsupportedOptionKeys = raw.keys
                .filter { !Self.supportedOptionKeys.contains($0) }
                .sorted()
        }
        if let typed = try? JSONDecoder().decode(AnalyzeUrlOptions.self, from: data) {
            return typed
        }
        optionDecodeFailed = true
        return AnalyzeUrlOptions(
            method: nil,
            charset: nil,
            headersMap: nil,
            headersString: nil,
            bodyString: nil,
            bodyAny: nil,
            retry: nil,
            type: nil,
            webView: nil,
            webJs: nil,
            js: nil,
            readTimeout: nil,
            callTimeout: nil
        )
    }

    private func normalizeRequest() -> (url: String, body: String?) {
        var requestURL = url
        var requestBody = body
        let lowerCharset = charset?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if method != "POST", let qRange = requestURL.range(of: "?") {
            let base = String(requestURL[..<qRange.lowerBound])
            let query = String(requestURL[qRange.upperBound...])
            let encoded = encodeParams(query, charset: lowerCharset, isQuery: true)
            requestURL = encoded.isEmpty ? base : "\(base)?\(encoded)"
        }

        if method == "POST",
           let b = requestBody?.trimmingCharacters(in: .whitespacesAndNewlines),
           !b.isEmpty {
            let lowerBody = b.lowercased()
            let isJsonOrXml = lowerBody.hasPrefix("{")
                || lowerBody.hasPrefix("[")
                || lowerBody.hasPrefix("<?xml")
            if !isJsonOrXml {
                requestBody = encodeParams(b, charset: lowerCharset, isQuery: false)
            }
        }
        return (requestURL, requestBody)
    }

    private func encodeParams(_ params: String, charset: String?, isQuery: Bool) -> String {
        let trimmed = params.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if charset == "escape" {
            return escapeEncode(trimmed, isQuery: isQuery)
        }
        if isQuery {
            return encodeByPairs(trimmed, plusForSpace: false)
        }
        return encodeByPairs(trimmed, plusForSpace: true)
    }

    private func encodeByPairs(_ text: String, plusForSpace: Bool) -> String {
        var result: [String] = []
        for pair in text.split(separator: "&", omittingEmptySubsequences: false) {
            let item = String(pair)
            if let eq = item.firstIndex(of: "=") {
                let key = String(item[..<eq])
                let value = String(item[item.index(after: eq)...])
                result.append("\(urlEncodeComponent(key, plusForSpace: plusForSpace))=\(urlEncodeComponent(value, plusForSpace: plusForSpace))")
            } else {
                result.append(urlEncodeComponent(item, plusForSpace: plusForSpace))
            }
        }
        return result.joined(separator: "&")
    }

    private func urlEncodeComponent(_ text: String, plusForSpace: Bool) -> String {
        // Normalize pre-encoded components so repeated passes do not double-encode `%XX`.
        let shouldTreatPlusAsSpace = plusForSpace && hasPercentEscapes(text)
        let decodeInput = shouldTreatPlusAsSpace ? text.replacingOccurrences(of: "+", with: "%20") : text
        let rawText = decodeInput.removingPercentEncoding ?? text
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+")
        let encoded = rawText.addingPercentEncoding(withAllowedCharacters: allowed) ?? rawText
        if plusForSpace {
            return encoded.replacingOccurrences(of: "%20", with: "+")
        }
        return encoded
    }

    private func hasPercentEscapes(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard bytes.count >= 3 else { return false }
        for index in 0..<(bytes.count - 2) where bytes[index] == UInt8(ascii: "%") {
            let h1 = bytes[index + 1]
            let h2 = bytes[index + 2]
            if isHexDigit(h1) && isHexDigit(h2) {
                return true
            }
        }
        return false
    }

    private func isHexDigit(_ byte: UInt8) -> Bool {
        (byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9"))
            || (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "f"))
            || (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "F"))
    }

    private func escapeEncode(_ text: String, isQuery: Bool) -> String {
        if isQuery {
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "&=+")
            return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
        }
        return text
            .replacingOccurrences(of: "%", with: "%25")
            .replacingOccurrences(of: " ", with: "%20")
            .replacingOccurrences(of: "+", with: "%2B")
            .replacingOccurrences(of: "&", with: "%26")
            .replacingOccurrences(of: "=", with: "%3D")
    }

    private func decodeDataURLData(_ dataURL: String) -> Data {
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

    private func hexString(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    private func mergedHeaders(for requestURL: String) -> [String: String] {
        var merged = headerMap
        guard merged.first(where: { $0.key.lowercased() == "cookie" }) == nil,
              let sourceKey = source?.getKey(),
              !sourceKey.isEmpty
        else { return merged }
        let runtime = SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey)
        if let cookie = resolveCookie(for: requestURL, cookieMap: runtime.cookieMap),
           !cookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            merged["Cookie"] = cookie
        }
        return merged
    }

    private func resolveCookie(for requestURL: String, cookieMap: [String: String]) -> String? {
        if let exact = cookieMap[requestURL], !exact.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return exact
        }
        guard let url = URL(string: requestURL), let host = url.host else { return nil }
        let hostLower = host.lowercased()
        if let hostCookie = cookieMap[hostLower], !hostCookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return hostCookie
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

    private func persistResponseCookies(_ response: StrResponse, requestURL: String) {
        guard let sourceKey = source?.getKey(), !sourceKey.isEmpty else { return }
        guard let setCookieHeader = response.headers.first(where: { $0.key.lowercased() == "set-cookie" })?.value else {
            return
        }
        let cookiePairs = extractCookiePairs(from: setCookieHeader)
        guard !cookiePairs.isEmpty else { return }
        let runtime = SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey)
        var map = runtime.cookieMap
        let existing = map[requestURL] ?? map[response.url] ?? ""
        let merged = mergeCookieString(existing: existing, incoming: cookiePairs)
        map[requestURL] = merged
        if let host = URL(string: requestURL)?.host?.lowercased(), !host.isEmpty {
            map[host] = merged
        }
        SourceRuntimeStateStore.shared.mutate(sourceKey: sourceKey) { state in
            state.cookieMap = map
        }
    }

    private func extractCookiePairs(from headerValue: String) -> String {
        // Keep only key=value pairs from Set-Cookie attributes.
        let parts = headerValue.components(separatedBy: ",")
        var pairs: [String] = []
        for part in parts {
            let item = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !item.isEmpty else { continue }
            let first = item.components(separatedBy: ";").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if first.contains("=") {
                pairs.append(first)
            }
        }
        return pairs.joined(separator: "; ")
    }

    private func mergeCookieString(existing: String, incoming: String) -> String {
        var map: [String: String] = [:]
        for pair in existing.components(separatedBy: ";") {
            let trimmed = pair.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let key = String(trimmed[..<eq]).trimmingCharacters(in: .whitespacesAndNewlines)
            let value = String(trimmed[trimmed.index(after: eq)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty { map[key] = value }
        }
        for pair in incoming.components(separatedBy: ";") {
            let trimmed = pair.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let key = String(trimmed[..<eq]).trimmingCharacters(in: .whitespacesAndNewlines)
            let value = String(trimmed[trimmed.index(after: eq)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty { map[key] = value }
        }
        return map.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }
}

private struct AnyCodable: Decodable {
    let value: Any

    init(_ value: Any) {
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intVal = try? container.decode(Int.self) {
            value = intVal
        } else if let dblVal = try? container.decode(Double.self) {
            value = dblVal
        } else if let boolVal = try? container.decode(Bool.self) {
            value = boolVal
        } else if let strVal = try? container.decode(String.self) {
            value = strVal
        } else if let arrVal = try? container.decode([AnyCodable].self) {
            value = arrVal.map { $0.value }
        } else if let dictVal = try? container.decode([String: AnyCodable].self) {
            value = dictVal.mapValues { $0.value }
        } else {
            value = NSNull()
        }
    }

}
