import Foundation
import CryptoSwift

public final class JSLibScopeManager: @unchecked Sendable {
    public static let shared = JSLibScopeManager()

    private var cache: [String: String] = [:]
    private let lock = NSLock()

    private init() {}

    public func resolve(jsLib: String?) -> String? {
        guard let jsLib else { return nil }
        let trimmed = jsLib.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let key = trimmed.md5()
        lock.lock()
        if let cached = cache[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let resolved = resolveInternal(trimmed)

        lock.lock()
        cache[key] = resolved
        lock.unlock()
        return resolved
    }

    public func clear(jsLib: String?) {
        guard let jsLib else { return }
        let key = jsLib.trimmingCharacters(in: .whitespacesAndNewlines).md5()
        lock.lock()
        cache.removeValue(forKey: key)
        lock.unlock()
    }

    private func resolveInternal(_ jsLib: String) -> String {
        guard let data = jsLib.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let map = obj as? [String: Any]
        else {
            return jsLib
        }

        var scripts: [String] = []
        for value in map.values {
            guard let url = value as? String,
                  let fetched = fetchScript(url: url),
                  !fetched.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { continue }
            scripts.append(fetched)
        }

        if scripts.isEmpty {
            return jsLib
        }
        return scripts.joined(separator: "\n\n")
    }

    private func fetchScript(url: String) -> String? {
        if url.hasPrefix("data:"),
           let comma = url.firstIndex(of: ",") {
            let payload = String(url[url.index(after: comma)...])
            return payload.removingPercentEncoding ?? payload
        }

        nonisolated(unsafe) var body: String?
        let sem = DispatchSemaphore(value: 0)
        Task {
            defer { sem.signal() }
            do {
                let response = try await URLSessionHTTPClient.shared.get(url: url, headers: [:])
                body = response.body
            } catch {
                body = nil
            }
        }
        sem.wait()
        return body
    }
}

public enum JSRuntimeBridge {
    public static func prepareEngine(_ engine: JSEngine,
                                     source: (any BaseSourceProtocol)?,
                                     bindings: [String: Any?] = [:],
                                     loadScripts: Bool = true,
                                     exposeBook: Bool = true) {
        let sourceKey = source?.getKey() ?? ""
        let state = SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey)

        engine.setGlobal("__swift_source_key", value: source?.getKey())
        engine.setGlobal("__swift_source_tag", value: source?.getTag())
        engine.setGlobal("__swift_enable_book_bridge", value: exposeBook)
        if !exposeBook {
            engine.setGlobal("book", value: nil)
        }
        engine.setGlobal("__swift_source_variable", value: state.sourceVariable)
        engine.setGlobal("__swift_login_info", value: state.loginInfo)
        engine.setGlobal("__swift_login_header", value: state.loginHeader)
        engine.setGlobal("__swift_cookie_map_json", value: jsonString(state.cookieMap))
        engine.setGlobal("__swift_kv_map_json", value: jsonString(state.kv))

        if loadScripts {
            _ = try? engine.evaluate(JSBridgePrelude.script)
            if let jsLib = JSLibScopeManager.shared.resolve(jsLib: source?.jsLib) {
                _ = try? engine.evaluate(jsLib)
            }
            if let helperScript = source.flatMap(extractHelperScript(from:)) {
                _ = try? engine.evaluate(helperScript)
            }
        }

        for (key, value) in bindings {
            engine.setGlobal(key, value: value)
        }
    }

    public static func persistState(_ engine: JSEngine, source: (any BaseSourceProtocol)?) {
        guard let sourceKey = source?.getKey(), !sourceKey.isEmpty else { return }
        guard let stateObj = engine.getGlobal("__legadoBridgeState") as? [String: Any?] else { return }
        let previous = SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey)

        let sourceVariableRaw = (stateObj["sourceVariable"] as? String) ?? ""
        let loginInfoRaw = (stateObj["loginInfo"] as? String) ?? ""
        let loginHeaderRaw = (stateObj["loginHeader"] as? String) ?? ""

        let sourceVariable = sourceVariableRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? previous.sourceVariable
            : sourceVariableRaw
        let loginInfo = loginInfoRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? previous.loginInfo
            : loginInfoRaw
        let loginHeader = loginHeaderRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? previous.loginHeader
            : loginHeaderRaw

        var kv: [String: String] = [:]
        if let kvMap = stateObj["kv"] as? [String: Any?] {
            for (k, v) in kvMap {
                kv[k] = v.map { String(describing: $0) } ?? ""
            }
        }
        kv = previous.kv.merging(kv) { _, new in new }

        var cookieMap: [String: String] = previous.cookieMap
        if let map = stateObj["cookieMap"] as? [String: Any?] {
            for (key, value) in map {
                let cookie = value.map { String(describing: $0) } ?? ""
                if cookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    cookieMap.removeValue(forKey: key)
                } else {
                    cookieMap[key] = cookie
                }
            }
        }

        SourceRuntimeStateStore.shared.set(
            sourceKey: sourceKey,
            state: SourceRuntimeState(
                sourceVariable: sourceVariable,
                loginInfo: loginInfo,
                loginHeader: loginHeader,
                cookieMap: cookieMap,
                kv: kv,
                autoLoginAttempted: previous.autoLoginAttempted,
                autoLoginSucceeded: previous.autoLoginSucceeded,
                lastErrorCode: previous.lastErrorCode
            )
        )
    }

    private static func jsonString(_ map: [String: String]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: map),
              let str = String(data: data, encoding: .utf8)
        else { return "{}" }
        return str
    }

    private static func extractHelperScript(from source: any BaseSourceProtocol) -> String? {
        guard let bookSource = source as? BookSource,
              let raw = bookSource.loginUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else { return nil }
        if NetworkUtils.isUrl(raw) {
            return nil
        }
        let lower = raw.lowercased()
        if lower.hasPrefix("@js:") {
            return String(raw.dropFirst(4))
        }
        if lower.hasPrefix("<js>"), let end = lower.range(of: "</js>") {
            return String(raw[raw.index(raw.startIndex, offsetBy: 4)..<end.lowerBound])
        }
        return raw
    }
}
