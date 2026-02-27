import Foundation

public struct SourceLoginRow: Sendable, Codable {
    public var name: String
    public var type: String
    public var action: String?

    public init(name: String, type: String, action: String? = nil) {
        self.name = name
        self.type = type
        self.action = action
    }
}

public struct SourceActionRow: Sendable, Codable {
    public var name: String
    public var type: String
    public var action: String?
    public var origin: String

    public init(name: String, type: String, action: String? = nil, origin: String) {
        self.name = name
        self.type = type
        self.action = action
        self.origin = origin
    }
}

public struct SourceLoginExecutionResult: Sendable, Codable {
    public var success: Bool
    public var message: String
    public var output: String?

    public init(success: Bool, message: String, output: String? = nil) {
        self.success = success
        self.message = message
        self.output = output
    }
}

public actor SourceLoginEngine {

    public init() {}

    public func loadLoginRows(source: BookSource) -> [SourceLoginRow] {
        guard let raw = source.loginUi?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else { return [] }

        if let rows = decodeRowsFromJSON(raw) {
            return rows
        }

        // Fallback to JS parsing to support non-standard JSON-like syntax used by many sources.
        let engine = JSEngine()
        JSRuntimeBridge.prepareEngine(engine, source: source, bindings: [:])
        guard let array = try? engine.evaluate("(\(raw))") as? [Any?] else {
            return []
        }
        return decodeRowsFromArray(array)
    }

    public func loadSourceActionRows(source: BookSource) -> [SourceActionRow] {
        var actions: [SourceActionRow] = []

        let loginRows = loadLoginRows(source: source)
            .filter { $0.type == "button" && !($0.action?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }
            .map { SourceActionRow(name: $0.name, type: $0.type, action: $0.action, origin: "loginUi") }
        actions.append(contentsOf: loginRows)

        if let raw = source.sourceActions?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            if let decoded = decodeRowsFromJSON(raw) {
                actions.append(contentsOf: decoded.map {
                    SourceActionRow(name: $0.name, type: $0.type, action: $0.action, origin: "sourceActions")
                })
            } else {
                let engine = JSEngine()
                JSRuntimeBridge.prepareEngine(engine, source: source, bindings: [:])
                if let array = try? engine.evaluate("(\(raw))") as? [Any?] {
                    actions.append(contentsOf: decodeRowsFromArray(array).map {
                        SourceActionRow(name: $0.name, type: $0.type, action: $0.action, origin: "sourceActions")
                    })
                }
            }
        }

        return actions
    }

    public func executeLogin(source: BookSource, formData: [String: String]) -> SourceLoginExecutionResult {
        let loginInfo = jsonString(formData) ?? "{}"
        SourceRuntimeStateStore.shared.merge(
            sourceKey: source.getKey(),
            state: SourceRuntimeState(sourceVariable: "", loginInfo: loginInfo, kv: [:])
        )

        guard let loginScript = extractLoginScript(source.loginUrl) else {
            return SourceLoginExecutionResult(success: true, message: "No login script")
        }

        let runner = """
        \(loginScript)
        if (typeof login === 'function') {
            login.apply(this);
            'ok';
        } else {
            throw new Error('Function login not implemented');
        }
        """

        let engine = JSEngine()
        JSRuntimeBridge.prepareEngine(engine, source: source, bindings: ["result": formData])
        do {
            let output = try engine.evaluate(runner)
            if let check = source.loginCheckJs?.trimmingCharacters(in: .whitespacesAndNewlines),
               !check.isEmpty,
               let checkValue = try? engine.evaluate(check),
               !toBool(checkValue) {
                JSRuntimeBridge.persistState(engine, source: source)
                return SourceLoginExecutionResult(
                    success: false,
                    message: "Login check failed",
                    output: output.map { String(describing: $0) }
                )
            }
            JSRuntimeBridge.persistState(engine, source: source)
            return SourceLoginExecutionResult(
                success: true,
                message: "Login executed",
                output: output.map { String(describing: $0) }
            )
        } catch {
            return SourceLoginExecutionResult(success: false, message: error.localizedDescription)
        }
    }

    public func executeButtonAction(source: BookSource,
                                    action: String,
                                    formData: [String: String]) -> SourceLoginExecutionResult {
        let trimmed = action.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SourceLoginExecutionResult(success: false, message: "Empty action")
        }

        if NetworkUtils.isUrl(trimmed) {
            return SourceLoginExecutionResult(success: true, message: "Open URL action", output: trimmed)
        }

        let loginScript = extractLoginScript(source.loginUrl) ?? ""
        let runner = "\(loginScript)\n\(trimmed)"

        let engine = JSEngine()
        JSRuntimeBridge.prepareEngine(engine, source: source, bindings: ["result": formData])
        do {
            let output = try engine.evaluate(runner)
            JSRuntimeBridge.persistState(engine, source: source)
            return SourceLoginExecutionResult(
                success: true,
                message: "Action executed",
                output: output.map { String(describing: $0) }
            )
        } catch {
            return SourceLoginExecutionResult(success: false, message: error.localizedDescription)
        }
    }

    public func executeSourceAction(source: BookSource,
                                    action: String,
                                    formData: [String: String]) -> SourceLoginExecutionResult {
        executeButtonAction(source: source, action: action, formData: formData)
    }

    // MARK: - Helpers

    private func decodeRowsFromJSON(_ raw: String) -> [SourceLoginRow]? {
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [Any]
        else { return nil }
        return decodeRowsFromArray(obj)
    }

    private func decodeRowsFromArray(_ array: [Any?]) -> [SourceLoginRow] {
        var rows: [SourceLoginRow] = []
        for item in array {
            guard let map = item as? [String: Any?] else { continue }
            let name = (map["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let type = (map["type"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if name.isEmpty || type.isEmpty { continue }
            rows.append(SourceLoginRow(name: name, type: type, action: map["action"] as? String))
        }
        return rows
    }

    private func extractLoginScript(_ loginUrl: String?) -> String? {
        guard let loginUrl = loginUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !loginUrl.isEmpty
        else { return nil }
        let lower = loginUrl.lowercased()
        if lower.hasPrefix("@js:") {
            return String(loginUrl.dropFirst(4))
        }
        if lower.hasPrefix("<js>"), let end = lower.range(of: "</js>") {
            return String(loginUrl[loginUrl.index(loginUrl.startIndex, offsetBy: 4)..<end.lowerBound])
        }
        return loginUrl
    }

    private func jsonString(_ map: [String: String]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: map),
              let str = String(data: data, encoding: .utf8)
        else { return nil }
        return str
    }

    private func toBool(_ value: Any?) -> Bool {
        switch value {
        case let b as Bool:
            return b
        case let n as Int:
            return n != 0
        case let n as Double:
            return n != 0
        case let s as String:
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if trimmed.isEmpty { return false }
            return !(trimmed == "false" || trimmed == "0" || trimmed == "null" || trimmed == "undefined")
        case nil:
            return false
        default:
            return true
        }
    }
}
