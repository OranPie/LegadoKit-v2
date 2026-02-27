import Foundation

enum HeaderRuleResolver {

    static func resolve(header: String?, source: (any BaseSourceProtocol)?) -> [String: String] {
        guard let raw = header?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return [:]
        }

        let rendered = renderIfJS(raw, source: source)
        return parseHeaderMap(rendered)
    }

    private static func renderIfJS(_ raw: String, source: (any BaseSourceProtocol)?) -> String {
        let lower = raw.lowercased()
        let script: String?
        if lower.hasPrefix("@js:") {
            script = String(raw.dropFirst(4))
        } else if lower.hasPrefix("<js>"), let end = lower.range(of: "</js>") {
            script = String(raw[raw.index(raw.startIndex, offsetBy: 4)..<end.lowerBound])
        } else {
            script = nil
        }

        guard let script, !script.isEmpty else { return raw }
        let engine = JSEngine()
        JSRuntimeBridge.prepareEngine(engine, source: source, bindings: [:])
        let value = try? engine.evaluate(script)
        JSRuntimeBridge.persistState(engine, source: source)
        return value.map { String(describing: $0) } ?? raw
    }

    private static func parseHeaderMap(_ text: String) -> [String: String] {
        guard let data = text.data(using: .utf8) else { return [:] }
        if let strict = try? JSONDecoder().decode([String: String].self, from: data) {
            return strict
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data),
              let map = obj as? [String: Any] else {
            return [:]
        }
        var output: [String: String] = [:]
        for (k, v) in map {
            output[k] = String(describing: v)
        }
        return output
    }
}
