import Foundation
import LegadoKit

@main
enum LegadoCLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        loadRuntimeStateIfNeeded()
        guard let command = args.first else {
            printUsage()
            Foundation.exit(1)
        }

        do {
            switch command {
            case "compat":
                guard args.count >= 2 else { throw CLIError.invalidArguments("compat <source-json-file>") }
                let sources = try loadSources(filePath: args[1])
                let profile = parseProfile(args: args)
                let reports = sources.map { BookSourceCompatibilityChecker.analyze(source: $0, profile: profile) }
                print(try prettyJSON(reports))

            case "explore":
                guard args.count >= 2 else { throw CLIError.invalidArguments("explore <source-json-file> [index]") }
                let sources = try loadSources(filePath: args[1])
                let source = try pickSource(sources, indexArg: args.count > 2 ? args[2] : nil)
                let engine = ExploreKindsEngine()
                let kinds = await engine.exploreKinds(source: source, refresh: true)
                print(try prettyJSON(kinds))

            case "login-ui":
                guard args.count >= 2 else { throw CLIError.invalidArguments("login-ui <source-json-file> [index]") }
                let sources = try loadSources(filePath: args[1])
                let source = try pickSource(sources, indexArg: args.count > 2 ? args[2] : nil)
                let engine = SourceLoginEngine()
                let rows = await engine.loadLoginRows(source: source)
                print(try prettyJSON(rows))

            case "login":
                guard args.count >= 3 else { throw CLIError.invalidArguments("login <source-json-file> <form-json> [index]") }
                let sources = try loadSources(filePath: args[1])
                let source = try pickSource(sources, indexArg: args.count > 3 ? args[3] : nil)
                let form = try decodeStringMap(args[2])
                let engine = SourceLoginEngine()
                let result = await engine.executeLogin(source: source, formData: form)
                print(try prettyJSON(result))

            case "debug":
                guard args.count >= 3 else { throw CLIError.invalidArguments("debug <source-json-file> <key> [index]") }
                let sources = try loadSources(filePath: args[1])
                let source = try pickSource(sources, indexArg: args.count > 3 ? args[3] : nil)
                let key = args[2]
                let engine = BookSourceDebugEngine()
                let result = await engine.run(source: source, key: key)
                print(try prettyJSON(result))

            case "debug-auth":
                guard args.count >= 4 else {
                    throw CLIError.invalidArguments("debug-auth <source-json-file> <key> <form-json> [action-js] [index]")
                }
                let sources = try loadSources(filePath: args[1])
                let actionArg: String?
                let indexArg: String?
                if args.count <= 4 {
                    actionArg = nil
                    indexArg = nil
                } else if args.count == 5, Int(args[4]) != nil {
                    actionArg = nil
                    indexArg = args[4]
                } else {
                    actionArg = args[4]
                    indexArg = args.count > 5 ? args[5] : nil
                }
                let source = try pickSource(sources, indexArg: indexArg)
                let form = try decodeStringMap(args[3])
                let loginEngine = SourceLoginEngine()
                let login = await loginEngine.executeLogin(source: source, formData: form)
                let actionResult: SourceLoginExecutionResult?
                if let actionArg, !actionArg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    actionResult = await loginEngine.executeSourceAction(source: source, action: actionArg, formData: form)
                } else {
                    actionResult = nil
                }
                let stateBeforeDebug = SourceRuntimeStateStore.shared.snapshot(sourceKey: source.getKey())
                let debugEngine = BookSourceDebugEngine()
                let debug = await debugEngine.run(source: source, key: args[2])
                let stateAfterDebug = SourceRuntimeStateStore.shared.snapshot(sourceKey: source.getKey())
                print(try prettyJSON(DebugAuthResponse(
                    login: login,
                    action: actionResult,
                    stateBeforeDebug: stateBeforeDebug,
                    stateAfterDebug: stateAfterDebug,
                    debug: debug
                )))

            case "search":
                guard args.count >= 3 else { throw CLIError.invalidArguments("search <source-json-file> <keyword> [page] [index]") }
                let sources = try loadSources(filePath: args[1])
                let page = Int(args.count > 3 ? args[3] : "1") ?? 1
                let source = try pickSource(sources, indexArg: args.count > 4 ? args[4] : nil)
                let flow = BookSourceFlowEngine()
                let books = try await flow.search(source: source, keyword: args[2], page: page)
                print(try prettyJSON(CLIResponse(
                    success: true,
                    data: books,
                    meta: makeMeta(source: source)
                )))

            case "detail":
                guard args.count >= 3 else { throw CLIError.invalidArguments("detail <source-json-file> <book-url> [index]") }
                let sources = try loadSources(filePath: args[1])
                let source = try pickSource(sources, indexArg: args.count > 3 ? args[3] : nil)
                let flow = BookSourceFlowEngine()
                let book = try await flow.detail(source: source, bookUrl: args[2])
                print(try prettyJSON(CLIResponse(
                    success: true,
                    data: book,
                    meta: makeMeta(source: source)
                )))

            case "toc", "chapters":
                guard args.count >= 3 else { throw CLIError.invalidArguments("\(command) <source-json-file> <book-url> [toc-url] [index]") }
                let sources = try loadSources(filePath: args[1])
                let tocArg: String?
                let indexArg: String?
                if args.count <= 3 {
                    tocArg = nil
                    indexArg = nil
                } else if args.count == 4, Int(args[3]) != nil {
                    tocArg = nil
                    indexArg = args[3]
                } else {
                    tocArg = args[3]
                    indexArg = args.count > 4 ? args[4] : nil
                }
                let source = try pickSource(sources, indexArg: indexArg)
                let flow = BookSourceFlowEngine()
                let chapters = try await flow.toc(source: source, bookUrl: args[2], tocUrlOverride: tocArg)
                print(try prettyJSON(CLIResponse(
                    success: true,
                    data: chapters,
                    meta: makeMeta(source: source)
                )))

            case "source-actions":
                guard args.count >= 2 else { throw CLIError.invalidArguments("source-actions <source-json-file> [index]") }
                let sources = try loadSources(filePath: args[1])
                let source = try pickSource(sources, indexArg: args.count > 2 ? args[2] : nil)
                let engine = SourceLoginEngine()
                let actions = await engine.loadSourceActionRows(source: source)
                print(try prettyJSON(CLIResponse(
                    success: true,
                    data: actions,
                    meta: makeMeta(source: source)
                )))

            case "run-action":
                guard args.count >= 3 else { throw CLIError.invalidArguments("run-action <source-json-file> <action-js-or-url> [form-json] [index]") }
                let sources = try loadSources(filePath: args[1])
                let form = args.count > 3 ? (try decodeStringMap(args[3])) : [:]
                let source = try pickSource(sources, indexArg: args.count > 4 ? args[4] : nil)
                let engine = SourceLoginEngine()
                let result = await engine.executeSourceAction(source: source, action: args[2], formData: form)
                print(try prettyJSON(CLIResponse(
                    success: result.success,
                    error: result.success ? nil : result.message,
                    data: result,
                    meta: makeMeta(source: source)
                )))

            case "request-preview":
                guard args.count >= 3 else { throw CLIError.invalidArguments("request-preview <source-json-file> <url-rule> [key] [page] [index]") }
                let sources = try loadSources(filePath: args[1])
                let key = args.count > 3 ? args[3] : nil
                let page = Int(args.count > 4 ? args[4] : "1")
                let source = try pickSource(sources, indexArg: args.count > 5 ? args[5] : nil)
                let analyzeUrl = AnalyzeUrl(
                    ruleUrl: args[2],
                    key: key,
                    page: page,
                    source: source
                )
                let preview = RequestPreview(
                    url: analyzeUrl.url,
                    method: analyzeUrl.method,
                    headers: analyzeUrl.headerMap,
                    body: analyzeUrl.body,
                    charset: analyzeUrl.charset,
                    type: analyzeUrl.type,
                    retry: analyzeUrl.retry,
                    readTimeout: analyzeUrl.readTimeout,
                    callTimeout: analyzeUrl.callTimeout,
                    optionDecodeFailed: analyzeUrl.optionDecodeFailed,
                    unsupportedOptionKeys: analyzeUrl.unsupportedOptionKeys
                )
                print(try prettyJSON(CLIResponse(
                    success: true,
                    data: preview,
                    meta: makeMeta(source: source)
                )))

            case "state":
                guard args.count >= 2 else { throw CLIError.invalidArguments("state <source-key>") }
                let sourceKey = args[1]
                let state = SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey)
                print(try prettyJSON(state))

            case "put-login-info":
                guard args.count >= 3 else { throw CLIError.invalidArguments("put-login-info <source-key> <json>") }
                SourceRuntimeAPI.putLoginInfo(sourceKey: args[1], info: args[2])
                print("ok")

            case "put-login-header":
                guard args.count >= 3 else { throw CLIError.invalidArguments("put-login-header <source-key> <json>") }
                SourceRuntimeAPI.putLoginHeader(sourceKey: args[1], header: args[2])
                print("ok")

            case "clear-state":
                guard args.count >= 2 else { throw CLIError.invalidArguments("clear-state <source-key>") }
                SourceRuntimeStateStore.shared.clear(sourceKey: args[1])
                print("ok")

            default:
                throw CLIError.invalidArguments("Unknown command: \(command)")
            }
            saveRuntimeStateIfNeeded()
        } catch {
            saveRuntimeStateIfNeeded()
            writeError("error: \(error)")
            printUsage()
            Foundation.exit(2)
        }
    }

    private static func loadSources(filePath: String) throws -> [BookSource] {
        let url = URL(fileURLWithPath: filePath)
        let data = try Data(contentsOf: url)
        if let sources = try? JSONDecoder().decode([BookSource].self, from: data) {
            return sources
        }
        if let source = try? JSONDecoder().decode(BookSource.self, from: data) {
            return [source]
        }
        throw CLIError.invalidData("Could not decode source JSON as BookSource or [BookSource]")
    }

    private static func pickSource(_ sources: [BookSource], indexArg: String?) throws -> BookSource {
        guard !sources.isEmpty else {
            throw CLIError.invalidData("No sources found")
        }
        let index = Int(indexArg ?? "0") ?? 0
        guard sources.indices.contains(index) else {
            throw CLIError.invalidArguments("Source index out of range: \(index)")
        }
        return sources[index]
    }

    private static func decodeStringMap(_ json: String) throws -> [String: String] {
        guard let data = json.data(using: .utf8),
              let map = try? JSONDecoder().decode([String: String].self, from: data) else {
            throw CLIError.invalidArguments("form-json must be JSON object, e.g. '{\"邮箱\":\"a@b.com\",\"密码\":\"123\"}'")
        }
        return map
    }

    private static func prettyJSON<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(value)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    private static func printUsage() {
        let text = """
        legado-cli commands:
          compat <source-json-file>
            [--profile corePragmatic|coreStrict|futureParity]
          explore <source-json-file> [index]
          search <source-json-file> <keyword> [page] [index]
          detail <source-json-file> <book-url> [index]
          toc <source-json-file> <book-url> [toc-url] [index]
          chapters <source-json-file> <book-url> [toc-url] [index]
          login-ui <source-json-file> [index]
          login <source-json-file> <form-json> [index]
          source-actions <source-json-file> [index]
          run-action <source-json-file> <action-js-or-url> [form-json] [index]
          request-preview <source-json-file> <url-rule> [key] [page] [index]
          debug <source-json-file> <key> [index]
          debug-auth <source-json-file> <key> <form-json> [action-js] [index]
          state <source-key>
          put-login-info <source-key> <json>
          put-login-header <source-key> <json>
          clear-state <source-key>
        """
        print(text)
    }

    private static func writeError(_ text: String) {
        guard let data = (text + "\n").data(using: .utf8) else { return }
        FileHandle.standardError.write(data)
    }

    private static func makeMeta(source: BookSource) -> CLIResponseMeta {
        let state = SourceRuntimeStateStore.shared.snapshot(sourceKey: source.getKey())
        return CLIResponseMeta(
            sourceKey: source.getKey(),
            autoLoginAttempted: state.autoLoginAttempted ?? false,
            autoLoginSucceeded: state.autoLoginSucceeded,
            hasLoginInfo: !state.loginInfo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            hasLoginHeader: !state.loginHeader.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            errorCode: state.lastErrorCode.isEmpty ? nil : state.lastErrorCode
        )
    }

    private static func parseProfile(args: [String]) -> BookSourceCompatibilityProfile {
        guard let idx = args.firstIndex(of: "--profile"), args.count > idx + 1 else {
            return .corePragmatic
        }
        let raw = args[idx + 1]
        return BookSourceCompatibilityProfile(rawValue: raw) ?? .corePragmatic
    }

    private static func runtimeStatePath() -> String? {
        if let env = ProcessInfo.processInfo.environment["LEGADO_RUNTIME_STATE_FILE"] {
            let trimmed = env.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return "/tmp/legado_runtime_state.json"
    }

    private static func loadRuntimeStateIfNeeded() {
        guard let path = runtimeStatePath() else { return }
        let url = URL(fileURLWithPath: path)
        guard let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode([String: SourceRuntimeState].self, from: data)
        else { return }
        SourceRuntimeStateStore.shared.replaceAll(state)
    }

    private static func saveRuntimeStateIfNeeded() {
        guard let path = runtimeStatePath() else { return }
        let url = URL(fileURLWithPath: path)
        let state = SourceRuntimeStateStore.shared.snapshotAll()
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

private enum CLIError: Error, CustomStringConvertible {
    case invalidArguments(String)
    case invalidData(String)

    var description: String {
        switch self {
        case .invalidArguments(let msg): return msg
        case .invalidData(let msg): return msg
        }
    }
}

private struct CLIResponseMeta: Encodable {
    var sourceKey: String
    var autoLoginAttempted: Bool
    var autoLoginSucceeded: Bool?
    var hasLoginInfo: Bool
    var hasLoginHeader: Bool
    var errorCode: String?
}

private struct CLIResponse<T: Encodable>: Encodable {
    var success: Bool
    var error: String? = nil
    var data: T
    var meta: CLIResponseMeta? = nil
}

private struct RequestPreview: Encodable {
    var url: String
    var method: String
    var headers: [String: String]
    var body: String?
    var charset: String?
    var type: String?
    var retry: Int
    var readTimeout: Int?
    var callTimeout: Int?
    var optionDecodeFailed: Bool
    var unsupportedOptionKeys: [String]
}

private struct DebugAuthResponse: Encodable {
    var login: SourceLoginExecutionResult
    var action: SourceLoginExecutionResult?
    var stateBeforeDebug: SourceRuntimeState
    var stateAfterDebug: SourceRuntimeState
    var debug: BookSourceDebugResult
}
