import Foundation
import CryptoSwift

/// Port of Legado's explore-kind parsing/caching logic used by source debug.
public actor ExploreKindsEngine {
    private var memoryCache: [String: [ExploreKind]] = [:]
    private var rawRuleCache: [String: String] = [:]

    public init() {}

    // MARK: - Public API

    /// Resolve discover categories from `BookSource.exploreUrl`.
    ///
    /// Supports:
    /// - Plain lines: `title::url`, separated by `&&` or newline
    /// - JSON array of `ExploreKind`
    /// - JS-prefixed forms: `@js:...` / `<js>...</js>`
    ///
    /// On parse/eval failure this returns one `ExploreKind` with `title = "ERROR:<message>"`.
    public func exploreKinds(source: BookSource, refresh: Bool = false) async -> [ExploreKind] {
        guard let exploreUrl = source.exploreUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !exploreUrl.isEmpty
        else { return [] }

        let cacheKey = Self.exploreKindsKey(sourceURL: source.bookSourceUrl, exploreUrl: exploreUrl)
        if refresh {
            memoryCache.removeValue(forKey: cacheKey)
            rawRuleCache.removeValue(forKey: cacheKey)
        } else if let cached = memoryCache[cacheKey] {
            return cached
        }

        do {
            let ruleString = try await resolveExploreRuleString(source: source, exploreUrl: exploreUrl, cacheKey: cacheKey)
            let parsed = try parseExploreKinds(ruleString)
            memoryCache[cacheKey] = parsed
            return parsed
        } catch {
            let failure = [ExploreKind(title: "ERROR:\(error.localizedDescription)", url: String(describing: error))]
            memoryCache[cacheKey] = failure
            return failure
        }
    }

    public func clearExploreKindsCache(source: BookSource) async {
        guard let exploreUrl = source.exploreUrl else { return }
        let key = Self.exploreKindsKey(sourceURL: source.bookSourceUrl, exploreUrl: exploreUrl)
        memoryCache.removeValue(forKey: key)
        rawRuleCache.removeValue(forKey: key)
    }

    // MARK: - Internal

    private func resolveExploreRuleString(source: BookSource, exploreUrl: String, cacheKey: String) async throws -> String {
        if !Self.isJSExploreRule(exploreUrl) {
            return exploreUrl
        }
        if let cached = rawRuleCache[cacheKey], !cached.isEmpty {
            return cached
        }

        let jsScript = try Self.extractJSScript(from: exploreUrl)
        let engine = JSEngine()
        JSRuntimeBridge.prepareEngine(engine, source: source, bindings: [:])
        let result = try engine.evaluate(jsScript, bindings: [:])
        JSRuntimeBridge.persistState(engine, source: source)
        let text = String(describing: result ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        rawRuleCache[cacheKey] = text
        return text
    }

    private func parseExploreKinds(_ ruleString: String) throws -> [ExploreKind] {
        let trimmed = ruleString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        if let data = trimmed.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([ExploreKind].self, from: data) {
            return decoded.filter { !($0.url?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) }
        }

        let tokens = trimmed
            .components(separatedBy: Self.exploreSplitRegex)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return tokens.map { token in
            let parts = token.components(separatedBy: "::")
            let title = parts.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let url = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines) : nil
            return ExploreKind(title: title, url: url)
        }
    }

    private static let exploreSplitRegex = try! NSRegularExpression(pattern: "(&&|\\n)+")

    private static func isJSExploreRule(_ exploreUrl: String) -> Bool {
        let lower = exploreUrl.lowercased()
        return lower.hasPrefix("@js:") || lower.hasPrefix("<js>")
    }

    private static func extractJSScript(from exploreUrl: String) throws -> String {
        if exploreUrl.lowercased().hasPrefix("@js:") {
            return String(exploreUrl.dropFirst(4))
        }
        if exploreUrl.lowercased().hasPrefix("<js>"),
           let end = exploreUrl.lowercased().range(of: "</js>") {
            return String(exploreUrl[exploreUrl.index(exploreUrl.startIndex, offsetBy: 4)..<end.lowerBound])
        }
        throw LegadoError.ruleParseError(rule: exploreUrl, detail: "Invalid JS explore rule")
    }

    private static func exploreKindsKey(sourceURL: String, exploreUrl: String) -> String {
        return (sourceURL + exploreUrl).md5()
    }
}

private extension String {
    func components(separatedBy regex: NSRegularExpression) -> [String] {
        let range = NSRange(startIndex..<endIndex, in: self)
        var segments: [String] = []
        var start = startIndex
        regex.enumerateMatches(in: self, range: range) { match, _, _ in
            guard let match,
                  let r = Range(match.range, in: self) else { return }
            segments.append(String(self[start..<r.lowerBound]))
            start = r.upperBound
        }
        segments.append(String(self[start..<endIndex]))
        return segments
    }
}
