import Foundation

public enum BookSourceCompatibilitySeverity: String, Sendable, Codable {
    case warning
    case error
}

public struct BookSourceCompatibilityIssue: Sendable, Codable {
    public var severity: BookSourceCompatibilitySeverity
    public var code: String
    public var field: String
    public var message: String

    public init(severity: BookSourceCompatibilitySeverity,
                code: String,
                field: String,
                message: String) {
        self.severity = severity
        self.code = code
        self.field = field
        self.message = message
    }
}

public enum BookSourceCompatibilityProfile: String, Sendable, Codable {
    case corePragmatic
    case coreStrict
    case futureParity
}

public struct BookSourceCompatibilityReport: Sendable, Codable {
    public var sourceName: String
    public var sourceURL: String
    public var profile: BookSourceCompatibilityProfile
    public var unknownRootFields: [String]
    public var unsupportedJSCalls: [String]
    public var issues: [BookSourceCompatibilityIssue]

    public init(sourceName: String,
                sourceURL: String,
                profile: BookSourceCompatibilityProfile,
                unknownRootFields: [String],
                unsupportedJSCalls: [String],
                issues: [BookSourceCompatibilityIssue]) {
        self.sourceName = sourceName
        self.sourceURL = sourceURL
        self.profile = profile
        self.unknownRootFields = unknownRootFields
        self.unsupportedJSCalls = unsupportedJSCalls
        self.issues = issues
    }

    public var hasBlockingIssues: Bool {
        issues.contains { $0.severity == .error }
    }
}

/// Static audit utility for checking whether a `BookSource` can run correctly with the current core engine.
///
/// This checker is intentionally conservative: if a source depends on unsupported JS bridge APIs or
/// runtime hooks currently not wired in Swift core, it reports blocking issues.
public enum BookSourceCompatibilityChecker {

    public static func analyze(source: BookSource,
                               rawObject: [String: Any]? = nil,
                               profile: BookSourceCompatibilityProfile = .corePragmatic) -> BookSourceCompatibilityReport {
        var issues: [BookSourceCompatibilityIssue] = []

        let unknownRootFields = unknownFields(in: rawObject)
        for field in unknownRootFields {
            issues.append(BookSourceCompatibilityIssue(
                severity: .warning,
                code: "unknown_root_field",
                field: field,
                message: "Field is present in source JSON but not modeled by BookSource."
            ))
        }

        appendUnusedRuleFieldWarnings(source: source, profile: profile, into: &issues)
        appendURLTransportOptionWarnings(source: source, profile: profile, into: &issues)

        appendProfileSpecificWarnings(source: source, profile: profile, into: &issues)

        let scripts = collectRuleScripts(source: source)
        let unsupportedJSCalls = findUnsupportedJSCalls(in: scripts)
        if !unsupportedJSCalls.isEmpty {
            let sampleCalls = unsupportedJSCalls.prefix(8).joined(separator: ", ")
            issues.append(BookSourceCompatibilityIssue(
                severity: .error,
                code: "unsupported_js_bridge_calls",
                field: "rules/js",
                message: "Rule scripts call unavailable JS bridge APIs (\(unsupportedJSCalls.count) unique). Sample: \(sampleCalls)."
            ))
        }

        return BookSourceCompatibilityReport(
            sourceName: source.bookSourceName,
            sourceURL: source.bookSourceUrl,
            profile: profile,
            unknownRootFields: unknownRootFields,
            unsupportedJSCalls: unsupportedJSCalls,
            issues: issues
        )
    }

    public static func analyzeArrayJSON(_ data: Data,
                                        profile: BookSourceCompatibilityProfile = .corePragmatic) throws -> [BookSourceCompatibilityReport] {
        let json = try JSONSerialization.jsonObject(with: data)
        guard let array = json as? [[String: Any]] else {
            throw LegadoError.invalidData
        }

        var reports: [BookSourceCompatibilityReport] = []
        reports.reserveCapacity(array.count)

        for raw in array {
            let itemData = try JSONSerialization.data(withJSONObject: raw)
            let source = try JSONDecoder().decode(BookSource.self, from: itemData)
            reports.append(analyze(source: source, rawObject: raw, profile: profile))
        }

        return reports
    }

    // MARK: - Internal

    private static let knownRootFields: Set<String> = [
        "bookSourceUrl", "bookSourceName", "bookSourceGroup", "bookSourceType",
        "bookSourceComment", "variableComment", "customOrder", "enabled",
        "enabledExplore", "lastUpdateTime", "respondTime", "weight",
        "concurrentRate", "header", "loginUrl", "loginUi", "loginCheckJs",
        "coverDecodeJs", "enabledCookieJar", "jsLib", "customButton", "eventListener", "sourceActions",
        "bookUrlPattern", "exploreUrl", "exploreScreen", "searchUrl",
        "ruleSearch", "ruleExplore", "ruleBookInfo", "ruleToc", "ruleContent", "ruleReview",
    ]

    private static func unknownFields(in rawObject: [String: Any]?) -> [String] {
        guard let rawObject else { return [] }
        return rawObject.keys.filter { !knownRootFields.contains($0) }.sorted()
    }

    private static func appendUnusedRuleFieldWarnings(source: BookSource,
                                                       profile: BookSourceCompatibilityProfile,
                                                       into issues: inout [BookSourceCompatibilityIssue]) {
        // These rule fields are present in models but not wired in the current WebBookEngine pipeline yet.
        let unsupportedRuleMappings: [(field: String, value: String?)] = [
            ("ruleSearch.checkKeyWord", source.ruleSearch?.checkKeyWord),
            ("ruleBookInfo.canReName", source.ruleBookInfo?.canReName),
            ("ruleBookInfo.downloadUrls", source.ruleBookInfo?.downloadUrls),
            ("ruleToc.preUpdateJs", source.ruleToc?.preUpdateJs),
            ("ruleToc.formatJs", source.ruleToc?.formatJs),
            ("ruleToc.updateTime", source.ruleToc?.updateTime),
            ("ruleContent.webJs", source.ruleContent?.webJs),
            ("ruleContent.sourceRegex", source.ruleContent?.sourceRegex),
            ("ruleContent.imageStyle", source.ruleContent?.imageStyle),
            ("ruleContent.imageDecode", source.ruleContent?.imageDecode),
            ("ruleContent.payAction", source.ruleContent?.payAction),
        ]

        for mapping in unsupportedRuleMappings {
            guard let value = mapping.value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
                continue
            }
            let severity: BookSourceCompatibilitySeverity = profile == .futureParity ? .error : .warning
            issues.append(BookSourceCompatibilityIssue(
                severity: severity,
                code: "rule_field_not_applied",
                field: mapping.field,
                message: "Rule field is configured but currently not applied by WebBookEngine."
            ))
        }
    }

    private static func appendProfileSpecificWarnings(source: BookSource,
                                                      profile: BookSourceCompatibilityProfile,
                                                      into issues: inout [BookSourceCompatibilityIssue]) {
        guard profile != .corePragmatic else { return }
        if let loginUI = source.loginUi?.trimmingCharacters(in: .whitespacesAndNewlines), !loginUI.isEmpty {
            issues.append(BookSourceCompatibilityIssue(
                severity: .warning,
                code: "ui_feature_outside_core",
                field: "loginUi",
                message: "loginUi includes UI semantics that are only headless in Swift core."
            ))
        }
        if source.customButton == true {
            issues.append(BookSourceCompatibilityIssue(
                severity: .warning,
                code: "ui_feature_outside_core",
                field: "customButton",
                message: "customButton requires UI behavior not implemented in Swift core."
            ))
        }
        if source.eventListener == true {
            issues.append(BookSourceCompatibilityIssue(
                severity: .warning,
                code: "ui_feature_outside_core",
                field: "eventListener",
                message: "eventListener hooks are outside current Swift core scope."
            ))
        }
    }

    private static let supportedAnalyzeUrlOptionKeys: Set<String> = [
        "method", "charset", "headers", "body", "retry", "type", "webView", "webJs", "js", "readTimeout", "callTimeout",
    ]

    private static func appendURLTransportOptionWarnings(source: BookSource,
                                                         profile: BookSourceCompatibilityProfile,
                                                         into issues: inout [BookSourceCompatibilityIssue]) {
        let candidates: [(field: String, value: String?)] = [
            ("searchUrl", source.searchUrl),
            ("exploreUrl", source.exploreUrl),
            ("loginUrl", source.loginUrl),
        ]

        for candidate in candidates {
            guard let raw = candidate.value?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty,
                  let optionJSON = extractAnalyzeUrlOptionJSON(from: raw) else {
                continue
            }

            guard let data = optionJSON.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                issues.append(BookSourceCompatibilityIssue(
                    severity: profile == .futureParity ? .error : .warning,
                    code: "url_option_json_invalid",
                    field: candidate.field,
                    message: "AnalyzeUrl options JSON cannot be parsed."
                ))
                continue
            }

            let unknown = object.keys.filter { !supportedAnalyzeUrlOptionKeys.contains($0) }.sorted()
            guard !unknown.isEmpty else { continue }
            issues.append(BookSourceCompatibilityIssue(
                severity: .warning,
                code: "url_option_unknown_key",
                field: candidate.field,
                message: "AnalyzeUrl options contain unsupported keys: \(unknown.joined(separator: ", "))."
            ))
        }
    }

    private static func extractAnalyzeUrlOptionJSON(from rule: String) -> String? {
        guard let split = rule.range(of: ",{") else { return nil }
        return String(rule[split.lowerBound...].dropFirst())
    }

    private static func collectRuleScripts(source: BookSource) -> [String] {
        var scripts: [String] = []

        let topLevelStrings = [
            source.searchUrl,
            source.exploreUrl,
            source.loginUrl,
            source.loginUi,
            source.jsLib,
            source.ruleBookInfo?.`init`,
            source.ruleBookInfo?.intro,
            source.ruleBookInfo?.tocUrl,
            source.ruleToc?.chapterList,
            source.ruleToc?.chapterUrl,
            source.ruleExplore?.bookUrl,
            source.ruleSearch?.bookUrl,
            source.ruleContent?.content,
        ]

        for text in topLevelStrings {
            guard let text else { continue }
            scripts.append(contentsOf: extractScripts(from: text))
        }

        return scripts
    }

    private static func extractScripts(from text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var scripts: [String] = []

        if trimmed.lowercased().hasPrefix("@js:") {
            scripts.append(String(trimmed.dropFirst(4)))
            return scripts
        }

        let nsText = trimmed as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let matches = jsBlockPattern.matches(in: trimmed, range: fullRange)
        for match in matches {
            guard match.numberOfRanges > 1 else { continue }
            let jsRange = match.range(at: 1)
            guard jsRange.location != NSNotFound else { continue }
            scripts.append(nsText.substring(with: jsRange))
        }

        if !matches.isEmpty {
            return scripts
        }

        if trimmed.contains("java.") || trimmed.contains("source.") || trimmed.contains("book.") {
            scripts.append(trimmed)
        }

        return scripts
    }

    private static let jsBlockPattern = try! NSRegularExpression(
        pattern: "<js>([\\s\\S]*?)</js>",
        options: [.caseInsensitive]
    )

    private static let bridgeCallPattern = try! NSRegularExpression(
        pattern: "\\b(java|source|book)\\.([A-Za-z_][A-Za-z0-9_]*)\\s*\\(",
        options: []
    )

    private static func findUnsupportedJSCalls(in scripts: [String]) -> [String] {
        var calls = Set<String>()
        for script in scripts {
            let nsScript = script as NSString
            let range = NSRange(location: 0, length: nsScript.length)
            let matches = bridgeCallPattern.matches(in: script, range: range)
            for match in matches {
                guard match.numberOfRanges >= 3 else { continue }
                let root = nsScript.substring(with: match.range(at: 1))
                let method = nsScript.substring(with: match.range(at: 2))
                let call = "\(root).\(method)"
                if !supportedBridgeCalls.contains(call) {
                    calls.insert(call)
                }
            }
        }
        return calls.sorted()
    }

    private static let supportedBridgeCalls: Set<String> = [
        "source.getVariable",
        "source.setVariable",
        "source.getKey",
        "source.getTag",
        "source.getLoginInfo",
        "source.putLoginInfo",
        "source.removeLoginInfo",
        "source.getLoginHeader",
        "source.getLoginHeaderMap",
        "source.putLoginHeader",
        "source.removeLoginHeader",
        "source.getLoginInfoMap",
        "book.getVariable",
        "book.setUseReplaceRule",
        "java.get",
        "java.put",
        "java.ajax",
        "java.connect",
        "java.base64Encode",
        "java.hexDecodeToString",
        "java.timeFormat",
        "java.getCookie",
        "java.log",
        "java.toast",
        "java.longToast",
        "java.deviceID",
        "java.androidId",
        "java.createSymmetricCrypto",
        "java.startBrowser",
        "java.startBrowserAwait",
        "java.startBrowserDp",
        "java.showReadingBrowser",
        "java.qread",
    ]
}
