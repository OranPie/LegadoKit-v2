import Foundation

/// Port of Legado's AnalyzeRule — the central rule engine.
/// Takes content (HTML/JSON/text) + rule string → dispatches to analyzers → returns extracted data.
public final class AnalyzeRule {

    // MARK: - State

    public var ruleData: (any RuleDataProtocol)?
    public var source: (any BaseSourceProtocol)?
    public var chapter: BookChapter?
    public var nextChapterUrl: String?

    public private(set) var content: Any?
    public private(set) var baseUrl: String?
    public private(set) var redirectUrl: URL?
    public private(set) var isJSON: Bool = false
    private var isRegex: Bool = false

    // Lazy analyzer instances (cached for same content)
    private var _analyzeByCSS: AnalyzeByCSS?
    private var _analyzeByXPath: AnalyzeByXPath?
    private var _analyzeByJSONPath: AnalyzeByJSONPath?

    // Caches
    private var stringRuleCache: [String: [SourceRule]] = [:]
    private var regexCache: [String: NSRegularExpression?] = [:]

    // JS engine (lazy)
    private var jsEngine: JSEngine?
    private var jsBridgePrepared: Bool = false
    private var jsLibPrepared: Bool = false

    // MARK: - Patterns

    // @js: or <js>...</js>
    private static let jsPattern = try! NSRegularExpression(
        pattern: "<js>([\\s\\S]*?)</js>|@js:([\\s\\S]*)",
        options: .caseInsensitive
    )
    // @put:{...}
    private static let putPattern = try! NSRegularExpression(
        pattern: "@put:(\\{[^}]+?\\})",
        options: .caseInsensitive
    )
    // @get:{...} or {{...}}
    private static let evalPattern = try! NSRegularExpression(
        pattern: "@get:\\{[^}]+?\\}|\\{\\{[\\s\\S]*?\\}\\}",
        options: .caseInsensitive
    )
    // $1, $2, etc.
    private static let regexGroupPattern = try! NSRegularExpression(
        pattern: "\\$\\d{1,2}"
    )

    // MARK: - Init

    public init(ruleData: (any RuleDataProtocol)? = nil,
                source: (any BaseSourceProtocol)? = nil) {
        self.ruleData = ruleData
        self.source = source
        self.content = nil
        self.baseUrl = nil
        self.redirectUrl = nil
        self.chapter = nil
        self.nextChapterUrl = nil
        self._analyzeByCSS = nil
        self._analyzeByXPath = nil
        self._analyzeByJSONPath = nil
        self.jsEngine = nil
    }

    // MARK: - setContent

    @discardableResult
    public func setContent(_ content: Any?, baseUrl: String? = nil) -> AnalyzeRule {
        guard let content = content else { return self }
        self.content = content
        if let str = content as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            isJSON = trimmed.hasPrefix("{") || trimmed.hasPrefix("[")
        } else {
            isJSON = false
        }
        if let baseUrl = baseUrl {
            self.baseUrl = baseUrl
            self.redirectUrl = URL(string: baseUrl)
        }
        _analyzeByCSS = nil
        _analyzeByXPath = nil
        _analyzeByJSONPath = nil
        return self
    }

    @discardableResult
    public func setBaseUrl(_ baseUrl: String?) -> AnalyzeRule {
        if let baseUrl = baseUrl {
            self.baseUrl = baseUrl
            self.redirectUrl = URL(string: baseUrl)
        }
        return self
    }

    @discardableResult
    public func setRedirectUrl(_ url: String) -> AnalyzeRule {
        self.redirectUrl = URL(string: url)
        return self
    }

    // MARK: - getString

    public func getElement(_ ruleStr: String?, mContent: Any? = nil, isUrl: Bool = false) -> Any? {
        guard let ruleStr = ruleStr, !ruleStr.isEmpty else { return nil }
        let ruleList = splitSourceRuleCached(ruleStr)
        return getElement(ruleList, mContent: mContent, isUrl: isUrl)
    }

    public func getElement(_ ruleList: [SourceRule], mContent: Any? = nil, isUrl: Bool = false) -> Any? {
        var result: Any? = mContent ?? content
        guard result != nil, !ruleList.isEmpty else { return nil }

        for var sourceRule in ruleList {
            putRule(sourceRule.putMap)
            makeUpRule(&sourceRule, result: result)
            guard result != nil else { continue }
            let rule = sourceRule.rule
            if !rule.trimmingCharacters(in: .whitespaces).isEmpty || sourceRule.replaceRegex.isEmpty {
                result = executeRuleElement(sourceRule, content: result, isUrl: isUrl)
            }
            if result != nil && !sourceRule.replaceRegex.isEmpty {
                result = replaceRegex(String(describing: result!), rule: sourceRule)
            }
        }
        return result
    }

    public func getString(_ ruleStr: String?, isUrl: Bool = false, unescape: Bool = true) -> String {
        guard let ruleStr = ruleStr, !ruleStr.isEmpty else { return "" }
        let ruleList = splitSourceRuleCached(ruleStr)
        return getString(ruleList, isUrl: isUrl, unescape: unescape)
    }

    public func getString(_ ruleList: [SourceRule], mContent: Any? = nil,
                           isUrl: Bool = false, unescape: Bool = true) -> String {
        var result: Any? = mContent ?? content
        guard result != nil, !ruleList.isEmpty else { return "" }

        for var sourceRule in ruleList {
            putRule(sourceRule.putMap)
            makeUpRule(&sourceRule, result: result)
            guard result != nil else { continue }
            let rule = sourceRule.rule
            if !rule.trimmingCharacters(in: .whitespaces).isEmpty || sourceRule.replaceRegex.isEmpty {
                result = executeRule(sourceRule, content: result, isUrl: isUrl)
            }
            if result != nil && !sourceRule.replaceRegex.isEmpty {
                result = replaceRegex(String(describing: result!), rule: sourceRule)
            }
        }

        let resultStr = result.map { String(describing: $0) } ?? ""
        var str = resultStr
        if unescape && str.contains("&") {
            str = str.htmlUnescape()
        }
        if isUrl {
            return str.trimmingCharacters(in: .whitespaces).isEmpty
                ? (baseUrl ?? "")
                : resolveURL(str, base: redirectUrl?.absoluteString ?? baseUrl ?? "")
        }
        return str
    }

    // MARK: - getStringList

    public func getStringList(_ ruleStr: String?, isUrl: Bool = false) -> [String]? {
        guard let ruleStr = ruleStr, !ruleStr.isEmpty else { return nil }
        let ruleList = splitSourceRuleCached(ruleStr)
        return getStringList(ruleList, isUrl: isUrl)
    }

    public func getStringList(_ ruleList: [SourceRule], mContent: Any? = nil,
                               isUrl: Bool = false) -> [String]? {
        var result: Any? = mContent ?? content
        guard result != nil, !ruleList.isEmpty else { return nil }

        for var sourceRule in ruleList {
            putRule(sourceRule.putMap)
            makeUpRule(&sourceRule, result: result)
            guard result != nil else { continue }
            let rule = sourceRule.rule
            if !rule.isEmpty {
                result = executeRuleList(sourceRule, content: result)
            }
            if !sourceRule.replaceRegex.isEmpty {
                if let list = result as? [String] {
                    result = list.map { replaceRegex($0, rule: sourceRule) }
                } else if let r = result {
                    result = replaceRegex(String(describing: r), rule: sourceRule)
                }
            }
        }

        guard let result = result else { return nil }
        var list: [String]
        if let strList = result as? [String] {
            list = strList
        } else if let str = result as? String {
            list = str.components(separatedBy: "\n")
        } else {
            list = [String(describing: result)]
        }

        if isUrl {
            let base = redirectUrl?.absoluteString ?? baseUrl ?? ""
            return list.compactMap { url in
                let abs = resolveURL(url, base: base)
                return abs.isEmpty ? nil : abs
            }
        }
        return list
    }

    // MARK: - getElements

    public func getElements(_ ruleStr: String) -> [Any] {
        var result: Any? = content
        let ruleList = splitSourceRule(ruleStr, allInOne: true)
        guard result != nil, !ruleList.isEmpty else { return [] }

        for var sourceRule in ruleList {
            putRule(sourceRule.putMap)
            guard result != nil else { continue }
            let rule = sourceRule.rule
            switch sourceRule.mode {
            case .regex:
                let regs = rule.components(separatedBy: "&&").filter { !$0.isEmpty }
                result = AnalyzeByRegex.getElements(String(describing: result!), regs: regs)
            case .js:
                result = evalJS(rule, result: result)
            case .json:
                result = getAnalyzeByJSONPath(result!).getList(rule)
            case .xPath:
                result = getAnalyzeByXPath(result!).getElements(rule)
            case .css:
                result = getAnalyzeByCSS(result!).getElements(rule)
            }
        }
        return (result as? [Any]) ?? []
    }

    // MARK: - splitSourceRule

    public func splitSourceRule(_ ruleStr: String?, allInOne: Bool = false) -> [SourceRule] {
        guard let ruleStr = ruleStr, !ruleStr.isEmpty else { return [] }
        var ruleList: [SourceRule] = []
        var mMode: RuleMode = .css
        var start = 0

        if allInOne && ruleStr.hasPrefix(":") {
            mMode = .regex
            isRegex = true
            start = 1
        } else if isRegex {
            mMode = .regex
        }

        let nsRule = ruleStr as NSString
        let range = NSRange(location: 0, length: nsRule.length)
        let jsMatches = Self.jsPattern.matches(in: ruleStr, range: range)

        for match in jsMatches {
            if match.range.location > start {
                let tmp = nsRule.substring(with: NSRange(location: start, length: match.range.location - start))
                    .trimmingCharacters(in: .whitespaces)
                if !tmp.isEmpty {
                    ruleList.append(buildSourceRule(tmp, mode: mMode))
                }
            }
            // group(2) is @js:, group(1) is <js>
            let jsContent: String
            if match.range(at: 2).location != NSNotFound {
                jsContent = nsRule.substring(with: match.range(at: 2))
            } else {
                jsContent = nsRule.substring(with: match.range(at: 1))
            }
            ruleList.append(SourceRule(rule: jsContent, mode: .js))
            start = match.range.location + match.range.length
        }

        if nsRule.length > start {
            let tmp = nsRule.substring(from: start).trimmingCharacters(in: .whitespaces)
            if !tmp.isEmpty {
                ruleList.append(buildSourceRule(tmp, mode: mMode))
            }
        }
        return ruleList
    }

    // MARK: - Variable System

    public func put(_ key: String, value: String) {
        if var ch = chapter {
            ch.putVariable(key: key, value: value)
            chapter = ch
        } else if var book = ruleData as? Book {
            book.putVariable(key: key, value: value)
            ruleData = book
        } else {
            ruleData?.putVariable(key: key, value: value)
        }
    }

    public func get(_ key: String) -> String {
        switch key {
        case "bookName":
            if let book = ruleData as? (any BaseBookProtocol) { return book.name }
        case "title":
            if let ch = chapter { return ch.title }
        default: break
        }
        return chapter?.getVariable(key: key)
            ?? (ruleData?.getVariable(key: key))
            ?? ""
    }

    // MARK: - JS Evaluation

    public func evalJS(_ jsStr: String, result: Any? = nil) -> Any? {
        let engine = getJSEngine()
        engine.setGlobal("__swift_book_variable", value: ruleData?.variable)
        engine.setGlobal("rssArticle", value: nil)
        JSRuntimeBridge.prepareEngine(engine, source: source, bindings: [
            "result": result,
            "baseUrl": baseUrl,
            "title": chapter?.title,
            "src": content,
            "nextChapterUrl": nextChapterUrl,
        ], loadScripts: false)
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

    // MARK: - Private Helpers

    private func splitSourceRuleCached(_ ruleStr: String) -> [SourceRule] {
        if let cached = stringRuleCache[ruleStr] { return cached }
        let list = splitSourceRule(ruleStr)
        stringRuleCache[ruleStr] = list
        return list
    }

    /// Build a SourceRule with mode detection and @put/@get/{{}} extraction
    private func buildSourceRule(_ ruleStr: String, mode: RuleMode) -> SourceRule {
        var sr = SourceRule(rule: ruleStr, mode: mode)

        // Skip mode detection for JS and Regex
        if mode != .js && mode != .regex {
            if ruleStr.lowercased().hasPrefix("@css:") {
                sr.mode = .css
                // keep full rule for @CSS: prefix handling
            } else if ruleStr.hasPrefix("@@") {
                sr.mode = .css
                sr.rule = String(ruleStr.dropFirst(2))
            } else if ruleStr.lowercased().hasPrefix("@xpath:") {
                sr.mode = .xPath
                sr.rule = String(ruleStr.dropFirst(7))
            } else if ruleStr.lowercased().hasPrefix("@json:") {
                sr.mode = .json
                sr.rule = String(ruleStr.dropFirst(6))
            } else if isJSON || ruleStr.hasPrefix("$.") || ruleStr.hasPrefix("$[") {
                sr.mode = .json
            } else if ruleStr.hasPrefix("/") {
                sr.mode = .xPath
            }
        }

        // Extract @put
        sr.rule = extractPut(sr.rule, putMap: &sr.putMap)

        // Extract @get and {{}}
        extractEvalParams(&sr)

        return sr
    }

    private func extractPut(_ ruleStr: String, putMap: inout [String: String]) -> String {
        var result = ruleStr
        let nsStr = ruleStr as NSString
        let range = NSRange(location: 0, length: nsStr.length)
        let matches = Self.putPattern.matches(in: ruleStr, range: range).reversed()
        for match in matches {
            let fullRange = match.range
            let jsonRange = match.range(at: 1)
            let jsonStr = nsStr.substring(with: jsonRange)
            if let data = jsonStr.data(using: .utf8),
               let map = try? JSONDecoder().decode([String: String].self, from: data) {
                putMap.merge(map) { _, new in new }
            }
            result = (result as NSString).replacingCharacters(in: fullRange, with: "")
        }
        return result
    }

    private func extractEvalParams(_ sr: inout SourceRule) {
        let rule = sr.rule
        let nsRule = rule as NSString
        let range = NSRange(location: 0, length: nsRule.length)
        let matches = Self.evalPattern.matches(in: rule, range: range)
        guard !matches.isEmpty else {
            // No @get or {{}} — split ## for regex
            splitHashRegex(&sr)
            return
        }

        // Has @get or {{}} — switch to regex mode if needed
        if sr.mode != .js && sr.mode != .regex {
            let firstMatch = matches[0]
            if firstMatch.range.location == 0 || !nsRule.substring(to: firstMatch.range.location).contains("##") {
                sr.mode = .regex
            }
        }

        var start = 0
        for match in matches {
            if match.range.location > start {
                let literal = nsRule.substring(with: NSRange(location: start, length: match.range.location - start))
                splitRegexParam(literal, sr: &sr)
            }
            let tmp = nsRule.substring(with: match.range)
            if tmp.lowercased().hasPrefix("@get:") {
                sr.ruleType.append(SourceRule.getRuleType)
                // Extract key from @get:{key}
                let keyStart = tmp.index(tmp.startIndex, offsetBy: 6)
                let keyEnd = tmp.index(before: tmp.endIndex)
                sr.ruleParam.append(String(tmp[keyStart..<keyEnd]))
            } else if tmp.hasPrefix("{{") {
                sr.ruleType.append(SourceRule.jsRuleType)
                let exprStart = tmp.index(tmp.startIndex, offsetBy: 2)
                let exprEnd = tmp.index(tmp.endIndex, offsetBy: -2)
                sr.ruleParam.append(String(tmp[exprStart..<exprEnd]))
            } else {
                splitRegexParam(tmp, sr: &sr)
            }
            start = match.range.location + match.range.length
        }
        if nsRule.length > start {
            let remaining = nsRule.substring(from: start)
            splitRegexParam(remaining, sr: &sr)
        }
    }

    /// Split $N capture group references in a literal segment
    private func splitRegexParam(_ ruleStr: String, sr: inout SourceRule) {
        let nsStr = ruleStr as NSString
        let range = NSRange(location: 0, length: nsStr.length)
        let parts = ruleStr.components(separatedBy: "##")
        let mainPart = parts[0]
        let nsMain = mainPart as NSString
        let mainRange = NSRange(location: 0, length: nsMain.length)
        let matches = Self.regexGroupPattern.matches(in: mainPart, range: mainRange)

        if !matches.isEmpty {
            if sr.mode != .js && sr.mode != .regex {
                sr.mode = .regex
            }
            var start = 0
            for match in matches {
                if match.range.location > start {
                    let literal = nsStr.substring(with: NSRange(location: start, length: match.range.location - start))
                    sr.ruleType.append(0)
                    sr.ruleParam.append(literal)
                }
                let groupRef = nsMain.substring(with: match.range)
                let groupNum = Int(groupRef.dropFirst()) ?? 0
                sr.ruleType.append(groupNum)
                sr.ruleParam.append(groupRef)
                start = match.range.location + match.range.length
            }
            if nsStr.length > start {
                sr.ruleType.append(0)
                sr.ruleParam.append(nsStr.substring(from: start))
            }
        } else {
            sr.ruleType.append(0)
            sr.ruleParam.append(ruleStr)
        }
    }

    private func splitHashRegex(_ sr: inout SourceRule) {
        let parts = sr.rule.components(separatedBy: "##")
        sr.rule = parts[0].trimmingCharacters(in: .whitespaces)
        if parts.count > 1 { sr.replaceRegex = parts[1] }
        if parts.count > 2 { sr.replacement = parts[2] }
        if parts.count > 3 { sr.replaceFirst = true }
    }

    /// Replace @get and {{}} placeholders in rule, then split ##
    private func makeUpRule(_ sr: inout SourceRule, result: Any?) {
        if !sr.ruleParam.isEmpty {
            var infoVal = ""
            var index = sr.ruleParam.count
            while index > 0 {
                index -= 1
                let regType = sr.ruleType[index]
                if regType > 0 {
                    // $N capture group
                    if let list = result as? [String], list.count > regType {
                        infoVal = list[regType] + infoVal
                    } else {
                        infoVal = sr.ruleParam[index] + infoVal
                    }
                } else if regType == SourceRule.jsRuleType {
                    // {{expression}}
                    let expr = sr.ruleParam[index]
                    if isRule(expr) {
                        let ruleList = splitSourceRule(expr)
                        let val = getString(ruleList)
                        infoVal = val + infoVal
                    } else {
                        if let jsResult = evalJS(expr, result: result) {
                            if let d = jsResult as? Double, d == d.rounded(.towardZero) {
                                infoVal = String(Int(d)) + infoVal
                            } else {
                                infoVal = String(describing: jsResult) + infoVal
                            }
                        }
                    }
                } else if regType == SourceRule.getRuleType {
                    infoVal = get(sr.ruleParam[index]) + infoVal
                } else {
                    infoVal = sr.ruleParam[index] + infoVal
                }
            }
            sr.rule = infoVal
        }
        // Only re-split ## if we rebuilt the rule from params
        // (otherwise splitHashRegex already handled it during buildSourceRule)
        if !sr.ruleParam.isEmpty {
            let parts = sr.rule.components(separatedBy: "##")
            sr.rule = parts[0].trimmingCharacters(in: .whitespaces)
            if parts.count > 1 { sr.replaceRegex = parts[1] }
            if parts.count > 2 { sr.replacement = parts[2] }
            if parts.count > 3 { sr.replaceFirst = true }
        }
    }

    private func isRule(_ str: String) -> Bool {
        str.hasPrefix("@") || str.hasPrefix("$.") || str.hasPrefix("$[") || str.hasPrefix("//")
    }

    private func putRule(_ map: [String: String]) {
        for (key, value) in map {
            put(key, value: getString(value))
        }
    }

    private func replaceRegex(_ result: String, rule: SourceRule) -> String {
        guard !rule.replaceRegex.isEmpty else { return result }
        return AnalyzeByRegex.replace(result, pattern: rule.replaceRegex,
                                       replacement: rule.replacement,
                                       replaceFirst: rule.replaceFirst)
    }

    // MARK: - Analyzer Dispatch

    private func executeRule(_ sr: SourceRule, content: Any?, isUrl: Bool = false) -> Any? {
        guard let content = content else { return nil }
        let rule = sr.rule
        switch sr.mode {
        case .js:
            return evalJS(rule, result: content)
        case .json:
            return getAnalyzeByJSONPath(content).getString(rule)
        case .xPath:
            return getAnalyzeByXPath(content).getString(rule)
        case .css:
            if isUrl {
                return getAnalyzeByCSS(content).getString0(rule)
            } else {
                return getAnalyzeByCSS(content).getString(rule)
            }
        case .regex:
            return rule
        }
    }

    private func executeRuleElement(_ sr: SourceRule, content: Any?, isUrl: Bool = false) -> Any? {
        guard let content = content else { return nil }
        let rule = sr.rule
        switch sr.mode {
        case .js:
            return evalJS(rule, result: content)
        case .json:
            return getAnalyzeByJSONPath(content).getObject(rule)
        case .xPath:
            return getAnalyzeByXPath(content).getString(rule)
        case .css:
            if isUrl {
                return getAnalyzeByCSS(content).getString0(rule)
            }
            return getAnalyzeByCSS(content).getString(rule)
        case .regex:
            return rule
        }
    }

    private func executeRuleList(_ sr: SourceRule, content: Any?) -> Any? {
        guard let content = content else { return nil }
        let rule = sr.rule
        switch sr.mode {
        case .js:
            return evalJS(rule, result: content)
        case .json:
            return getAnalyzeByJSONPath(content).getStringList(rule)
        case .xPath:
            return getAnalyzeByXPath(content).getStringList(rule)
        case .css:
            return getAnalyzeByCSS(content).getStringList(rule)
        case .regex:
            return rule
        }
    }

    // MARK: - Lazy Analyzers

    private func getAnalyzeByCSS(_ obj: Any) -> AnalyzeByCSS {
        if let cached = _analyzeByCSS, obj as AnyObject === content as AnyObject {
            return cached
        }
        let analyzer = try! AnalyzeByCSS(obj)
        if obj as AnyObject === content as AnyObject {
            _analyzeByCSS = analyzer
        }
        return analyzer
    }

    private func getAnalyzeByXPath(_ obj: Any) -> AnalyzeByXPath {
        if let cached = _analyzeByXPath, obj as AnyObject === content as AnyObject {
            return cached
        }
        let analyzer = try! AnalyzeByXPath(obj)
        if obj as AnyObject === content as AnyObject {
            _analyzeByXPath = analyzer
        }
        return analyzer
    }

    private func getAnalyzeByJSONPath(_ obj: Any) -> AnalyzeByJSONPath {
        if let cached = _analyzeByJSONPath, obj as AnyObject === content as AnyObject {
            return cached
        }
        let analyzer = try! AnalyzeByJSONPath(obj)
        if obj as AnyObject === content as AnyObject {
            _analyzeByJSONPath = analyzer
        }
        return analyzer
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
        JSRuntimeBridge.prepareEngine(engine, source: source, bindings: [:])
    }
}

// MARK: - URL Resolution

func resolveURL(_ url: String, base: String) -> String {
    let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return "" }
    if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") || trimmed.hasPrefix("data:") {
        return trimmed
    }
    guard let baseURL = URL(string: base),
          let resolved = URL(string: trimmed, relativeTo: baseURL) else {
        return trimmed
    }
    return resolved.absoluteString
}

// MARK: - HTML Unescape

extension String {
    func htmlUnescape() -> String {
        var result = self
        let entities: [(String, String)] = [
            ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
            ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"),
            ("&nbsp;", " "),
        ]
        for (entity, char) in entities {
            result = result.replacingOccurrences(of: entity, with: char)
        }
        // Handle numeric entities &#NNN; and &#xHHH;
        let numericPattern = try! NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);")
        let nsResult = NSMutableString(string: result)
        let matches = numericPattern.matches(in: result, range: NSRange(location: 0, length: nsResult.length))
        for match in matches.reversed() {
            let isHex = nsResult.substring(with: match.range(at: 1)) == "x"
            let numStr = nsResult.substring(with: match.range(at: 2))
            let radix = isHex ? 16 : 10
            if let code = UInt32(numStr, radix: radix), let scalar = Unicode.Scalar(code) {
                nsResult.replaceCharacters(in: match.range, with: String(Character(scalar)))
            }
        }
        return nsResult as String
    }
}
