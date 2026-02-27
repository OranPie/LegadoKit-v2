import Foundation
import Testing
@testable import LegadoKit

@Suite("Real Source Compatibility Tests")
struct RealSourceCompatibilityTests {

    private func loadFixture(_ name: String) throws -> Data {
        let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures")!
        return try Data(contentsOf: url)
    }

    @Test func realSourceDecodes() throws {
        let data = try loadFixture("langge_real_source.json")
        let sources = try JSONDecoder().decode([BookSource].self, from: data)

        #expect(sources.count == 1)
        #expect(sources[0].bookSourceName.contains("大灰狼"))
        #expect(sources[0].searchUrl?.contains("<js>") == true)
        #expect(sources[0].exploreUrl?.contains("<js>") == true)
    }

    @Test func compatibilityReportFindsCurrentGaps() throws {
        let data = try loadFixture("langge_real_source.json")
        let reports = try BookSourceCompatibilityChecker.analyzeArrayJSON(data)

        #expect(reports.count == 1)
        let report = reports[0]

        #expect(report.sourceName.contains("大灰狼"))
        #expect(!report.unknownRootFields.contains("customButton"))
        #expect(!report.unknownRootFields.contains("eventListener"))

        #expect(!report.unsupportedJSCalls.contains("java.ajax"))
        #expect(!report.unsupportedJSCalls.contains("source.getVariable"))
        #expect(!report.unsupportedJSCalls.contains("source.setVariable"))

        #expect(!report.issues.contains { $0.code == "js_lib_not_loaded" })
        #expect(!report.issues.contains { $0.code == "unsupported_js_bridge_calls" })
        #expect(report.issues.contains {
            $0.code == "rule_field_not_applied" && $0.field == "ruleContent.imageStyle"
        })
        #expect(!report.issues.contains { $0.code == "login_ui_not_supported" })
        #expect(!report.issues.contains { $0.code == "login_flow_not_executed" })
        #expect(!report.hasBlockingIssues)
    }

    @Test func strictProfileAddsUiScopeWarnings() throws {
        let data = try loadFixture("langge_real_source.json")
        let reports = try BookSourceCompatibilityChecker.analyzeArrayJSON(data, profile: .coreStrict)
        #expect(reports.count == 1)
        let report = reports[0]
        #expect(report.profile == .coreStrict)
        #expect(report.issues.contains { $0.code == "ui_feature_outside_core" && $0.field == "loginUi" })
    }

    @Test func futureParityEscalatesRuleFieldSeverityToError() throws {
        let data = try loadFixture("langge_real_source.json")
        let reports = try BookSourceCompatibilityChecker.analyzeArrayJSON(data, profile: .futureParity)
        #expect(reports.count == 1)
        let report = reports[0]
        #expect(report.profile == .futureParity)
        #expect(report.issues.contains {
            $0.code == "rule_field_not_applied"
                && $0.field == "ruleContent.imageStyle"
                && $0.severity == .error
        })
    }

    @Test func compatibilityWarnsUnknownAnalyzeUrlOptionKeys() {
        var source = BookSource()
        source.bookSourceUrl = "https://compat-options.example"
        source.bookSourceName = "Compat Options"
        source.searchUrl = "https://example.com/search,{\"method\":\"GET\",\"foo\":1}"

        let report = BookSourceCompatibilityChecker.analyze(source: source)
        #expect(report.issues.contains {
            $0.code == "url_option_unknown_key"
                && $0.field == "searchUrl"
                && $0.message.contains("foo")
        })
    }

    @Test func compatibilityWarnsInvalidAnalyzeUrlOptionJSON() {
        var source = BookSource()
        source.bookSourceUrl = "https://compat-options-invalid.example"
        source.bookSourceName = "Compat Options Invalid"
        source.searchUrl = "https://example.com/search,{\"method\":\"GET\""

        let report = BookSourceCompatibilityChecker.analyze(source: source)
        #expect(report.issues.contains {
            $0.code == "url_option_json_invalid" && $0.field == "searchUrl"
        })

        let strictReport = BookSourceCompatibilityChecker.analyze(source: source, profile: .futureParity)
        #expect(strictReport.issues.contains {
            $0.code == "url_option_json_invalid"
                && $0.field == "searchUrl"
                && $0.severity == .error
        })
    }

    @Test func exploreKindsResolveForThisSourceWithRuntimeBridge() async throws {
        let data = try loadFixture("langge_real_source.json")
        let sources = try JSONDecoder().decode([BookSource].self, from: data)

        let engine = ExploreKindsEngine()
        let kinds = await engine.exploreKinds(source: sources[0], refresh: true)

        #expect(kinds.count > 10)
        #expect(!kinds[0].title.hasPrefix("ERROR:"))
    }

    @Test func loginUiRowsCanBeLoadedFromRealSource() async throws {
        let data = try loadFixture("langge_real_source.json")
        let sources = try JSONDecoder().decode([BookSource].self, from: data)

        let loginEngine = SourceLoginEngine()
        let rows = await loginEngine.loadLoginRows(source: sources[0])

        #expect(rows.count > 20)
        #expect(rows.contains { $0.type == "button" && $0.name.contains("登录") })
    }

    @Test func loginExecutionPersistsRuntimeState() async {
        SourceRuntimeStateStore.shared.clear(sourceKey: "https://state.example")

        var source = BookSource()
        source.bookSourceUrl = "https://state.example"
        source.bookSourceName = "State Source"
        source.loginUrl = """
        @js:
        function login() {
            source.setVariable('logged');
            java.put('token', 'abc');
            return 'ok';
        }
        """

        let loginEngine = SourceLoginEngine()
        let result = await loginEngine.executeLogin(source: source, formData: ["u": "a"])
        let state = SourceRuntimeStateStore.shared.snapshot(sourceKey: source.bookSourceUrl)

        #expect(result.success)
        #expect(state.sourceVariable == "logged")
        #expect(state.kv["token"] == "abc")
    }

    @Test func loginExecutionPersistsCookieMapForLaterActions() async {
        let sourceKey = "https://cookie-state.example"
        SourceRuntimeStateStore.shared.clear(sourceKey: sourceKey)

        var source = BookSource()
        source.bookSourceUrl = sourceKey
        source.bookSourceName = "Cookie Source"
        source.loginUrl = """
        @js:
        function login() {
            cookie.setCookie('https://cookie.example', 'qttoken=abc; deviceId=dev1');
            return 'ok';
        }
        """

        let loginEngine = SourceLoginEngine()
        let loginResult = await loginEngine.executeLogin(source: source, formData: [:])
        #expect(loginResult.success)

        let state = SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey)
        #expect(state.cookieMap["https://cookie.example"]?.contains("qttoken=abc") == true)

        let action = "cookie.getKey('https://cookie.example', 'qttoken')"
        let actionResult = await loginEngine.executeButtonAction(source: source, action: action, formData: [:])
        #expect(actionResult.success)
        #expect(actionResult.output == "abc")
    }

    @Test func loginButtonActionCanPersistLoginHeader() async {
        SourceRuntimeStateStore.shared.clear(sourceKey: "https://header.example")

        var source = BookSource()
        source.bookSourceUrl = "https://header.example"
        source.bookSourceName = "Header Source"
        source.loginUrl = "@js:function noop(){}"

        let loginEngine = SourceLoginEngine()
        let action = "source.putLoginHeader('{\"Cookie\":\"sid=abc\"}');'done';"
        let result = await loginEngine.executeButtonAction(source: source, action: action, formData: [:])
        let state = SourceRuntimeStateStore.shared.snapshot(sourceKey: source.bookSourceUrl)

        #expect(result.success)
        #expect(state.loginHeader.contains("sid=abc"))
    }
}
