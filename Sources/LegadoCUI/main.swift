import Foundation
import LegadoKit
#if os(Linux)
import Glibc
#else
import Darwin
#endif

@main
enum LegadoCUI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        loadRuntimeStateIfNeeded()
        guard let command = args.first else {
            guard isatty(STDIN_FILENO) == 1 else {
                printUsage()
                Foundation.exit(1)
            }
            do {
                try await runInteractive(initialSourceInput: nil)
                saveRuntimeStateIfNeeded()
                Foundation.exit(0)
            } catch {
                saveRuntimeStateIfNeeded()
                writeError("error: \(error)")
                Foundation.exit(2)
            }
        }

        do {
            switch command {
            case "interactive", "cui", "tui":
                guard isatty(STDIN_FILENO) == 1 else {
                    throw CLIError.invalidArguments("interactive mode requires a TTY terminal")
                }
                try await runInteractive(initialSourceInput: args.count > 1 ? args[1] : nil)

            case "load", "list-sources":
                guard args.count >= 2 else { throw CLIError.invalidArguments("\(command) <source-input>") }
                let sources = try loadSources(sourceInput: args[1])
                let items = sources.enumerated().map { index, source in
                    SourceSummary(
                        index: index,
                        name: source.bookSourceName,
                        key: source.getKey(),
                        type: source.bookSourceType,
                        enabled: source.enabled
                    )
                }
                print(try prettyJSON(CLIResponse(success: true, data: items)))

            case "compat":
                guard args.count >= 2 else { throw CLIError.invalidArguments("compat <source-input>") }
                let sources = try loadSources(sourceInput: args[1])
                let profile = parseProfile(args: args)
                let reports = sources.map { BookSourceCompatibilityChecker.analyze(source: $0, profile: profile) }
                print(try prettyJSON(reports))

            case "explore":
                guard args.count >= 2 else { throw CLIError.invalidArguments("explore <source-input> [index]") }
                let sources = try loadSources(sourceInput: args[1])
                let source = try pickSource(sources, indexArg: args.count > 2 ? args[2] : nil)
                let engine = ExploreKindsEngine()
                let kinds = await engine.exploreKinds(source: source, refresh: true)
                print(try prettyJSON(kinds))

            case "login-ui":
                guard args.count >= 2 else { throw CLIError.invalidArguments("login-ui <source-input> [index]") }
                let sources = try loadSources(sourceInput: args[1])
                let source = try pickSource(sources, indexArg: args.count > 2 ? args[2] : nil)
                let engine = SourceLoginEngine()
                let rows = await engine.loadLoginRows(source: source)
                print(try prettyJSON(rows))

            case "login":
                guard args.count >= 3 else { throw CLIError.invalidArguments("login <source-input> <form-json> [index]") }
                let sources = try loadSources(sourceInput: args[1])
                let source = try pickSource(sources, indexArg: args.count > 3 ? args[3] : nil)
                let form = try decodeStringMap(args[2])
                let engine = SourceLoginEngine()
                let result = await engine.executeLogin(source: source, formData: form)
                print(try prettyJSON(result))

            case "debug":
                guard args.count >= 3 else { throw CLIError.invalidArguments("debug <source-input> <key> [index]") }
                let sources = try loadSources(sourceInput: args[1])
                let source = try pickSource(sources, indexArg: args.count > 3 ? args[3] : nil)
                let key = args[2]
                let engine = BookSourceDebugEngine()
                let result = await engine.run(source: source, key: key)
                print(try prettyJSON(result))

            case "debug-auth":
                guard args.count >= 4 else {
                    throw CLIError.invalidArguments("debug-auth <source-input> <key> <form-json> [action-js] [index]")
                }
                let sources = try loadSources(sourceInput: args[1])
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
                guard args.count >= 3 else { throw CLIError.invalidArguments("search <source-input> <keyword> [page] [index]") }
                let sources = try loadSources(sourceInput: args[1])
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
                guard args.count >= 3 else { throw CLIError.invalidArguments("detail <source-input> <book-url> [index]") }
                let sources = try loadSources(sourceInput: args[1])
                let source = try pickSource(sources, indexArg: args.count > 3 ? args[3] : nil)
                let flow = BookSourceFlowEngine()
                let book = try await flow.detail(source: source, bookUrl: args[2])
                print(try prettyJSON(CLIResponse(
                    success: true,
                    data: book,
                    meta: makeMeta(source: source)
                )))

            case "toc", "chapters":
                guard args.count >= 3 else { throw CLIError.invalidArguments("\(command) <source-input> <book-url> [toc-url] [index]") }
                let sources = try loadSources(sourceInput: args[1])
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
                guard args.count >= 2 else { throw CLIError.invalidArguments("source-actions <source-input> [index]") }
                let sources = try loadSources(sourceInput: args[1])
                let source = try pickSource(sources, indexArg: args.count > 2 ? args[2] : nil)
                let engine = SourceLoginEngine()
                let actions = await engine.loadSourceActionRows(source: source)
                print(try prettyJSON(CLIResponse(
                    success: true,
                    data: actions,
                    meta: makeMeta(source: source)
                )))

            case "run-action":
                guard args.count >= 3 else { throw CLIError.invalidArguments("run-action <source-input> <action-js-or-url> [form-json] [index]") }
                let sources = try loadSources(sourceInput: args[1])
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
                guard args.count >= 3 else { throw CLIError.invalidArguments("request-preview <source-input> <url-rule> [key] [page] [index]") }
                let sources = try loadSources(sourceInput: args[1])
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

    private static func loadSources(sourceInput: String) throws -> [BookSource] {
        let specs = sourceInput
            .split(separator: ";")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !specs.isEmpty else {
            throw CLIError.invalidArguments("source-input is empty")
        }
        var all: [BookSource] = []
        for spec in specs {
            let data = try loadSourceData(spec: spec)
            if let sources = try? JSONDecoder().decode([BookSource].self, from: data) {
                all.append(contentsOf: sources)
                continue
            }
            if let source = try? JSONDecoder().decode(BookSource.self, from: data) {
                all.append(source)
                continue
            }
            throw CLIError.invalidData("Could not decode source spec: \(spec)")
        }
        return all
    }

    private static func loadSourceData(spec: String) throws -> Data {
        let lowered = spec.lowercased()
        if lowered.hasPrefix("http://") || lowered.hasPrefix("https://") {
            guard let url = URL(string: spec) else {
                throw CLIError.invalidArguments("Invalid source URL: \(spec)")
            }
            return try Data(contentsOf: url)
        }
        let url = URL(fileURLWithPath: spec)
        return try Data(contentsOf: url)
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
        legado-cui commands:
          interactive|cui|tui [source-input]
          load|list-sources <source-input>
          compat <source-input>
            [--profile corePragmatic|coreStrict|futureParity]
          explore <source-input> [index]
          search <source-input> <keyword> [page] [index]
          detail <source-input> <book-url> [index]
          toc <source-input> <book-url> [toc-url] [index]
          chapters <source-input> <book-url> [toc-url] [index]
          login-ui <source-input> [index]
          login <source-input> <form-json> [index]
          source-actions <source-input> [index]
          run-action <source-input> <action-js-or-url> [form-json] [index]
          request-preview <source-input> <url-rule> [key] [page] [index]
          debug <source-input> <key> [index]
          debug-auth <source-input> <key> <form-json> [action-js] [index]
          state <source-key>
          put-login-info <source-key> <json>
          put-login-header <source-key> <json>
          clear-state <source-key>

        source-input:
          1) Local json file path
          2) HTTP/HTTPS URL to json
          3) Multi-source list joined by ';' (file/url mix allowed)
        """
        print(text)
    }

    private static func runInteractive(initialSourceInput: String?) async throws {
        var screen = CUIScreen(
            sourceInput: initialSourceInput?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            selectedMenu: 0,
            selectedSourceIndex: 0,
            outputLines: ["Use Up/Down + Enter. Press q to quit."]
        )
        if !screen.sourceInput.isEmpty {
            do {
                screen.sources = try loadSources(sourceInput: screen.sourceInput)
                screen.outputLines = ["Loaded \(screen.sources.count) source(s)."]
            } catch {
                screen.outputLines = ["Load failed: \(error)"]
            }
        }

        let terminal = try RawTerminalMode()
        terminal.hideCursor()
        defer {
            terminal.showCursor()
            terminal.restore()
            print("")
        }

        var shouldQuit = false
        while !shouldQuit {
            drawInteractiveScreen(screen)
            switch readKey() {
            case .up:
                screen.selectedMenu = max(0, screen.selectedMenu - 1)
            case .down:
                screen.selectedMenu = min(CUIMenu.allCases.count - 1, screen.selectedMenu + 1)
            case .quit:
                shouldQuit = true
            case .enter:
                terminal.restore()
                do {
                    try await runInteractiveAction(&screen)
                } catch {
                    screen.outputLines = ["Action failed: \(error)"]
                }
                try terminal.enableRaw()
                terminal.hideCursor()
            case .none:
                break
            }
        }
    }

    private static func runInteractiveAction(_ screen: inout CUIScreen) async throws {
        guard let menu = CUIMenu(rawValue: screen.selectedMenu) else { return }
        switch menu {
        case .loadSources:
            let input = promptLine("source-input [\(screen.sourceInput.isEmpty ? "empty" : screen.sourceInput)]")
            if !input.isEmpty {
                screen.sourceInput = input
            }
            screen.sources = try loadSources(sourceInput: screen.sourceInput)
            screen.selectedSourceIndex = min(screen.selectedSourceIndex, max(0, screen.sources.count - 1))
            screen.outputLines = ["Loaded \(screen.sources.count) source(s)."]
        case .listSources:
            screen.outputLines = sourceListLines(screen.sources, selected: screen.selectedSourceIndex)
        case .pickSource:
            let raw = promptLine("source index [\(screen.selectedSourceIndex)]")
            if let value = Int(raw), screen.sources.indices.contains(value) {
                screen.selectedSourceIndex = value
                screen.outputLines = ["Selected source[\(value)] \(screen.sources[value].bookSourceName)"]
            } else {
                screen.outputLines = ["Invalid source index."]
            }
        case .search:
            let source = try requireSource(screen)
            let keyword = promptLine("keyword")
            let page = Int(promptLine("page [1]")) ?? 1
            let flow = BookSourceFlowEngine()
            let result = try await flow.search(source: source, keyword: keyword, page: page)
            screen.outputLines = summarizeJSON(result)
        case .detail:
            let source = try requireSource(screen)
            let bookURL = promptLine("book-url")
            let flow = BookSourceFlowEngine()
            let result = try await flow.detail(source: source, bookUrl: bookURL)
            screen.outputLines = summarizeJSON(result)
        case .toc:
            let source = try requireSource(screen)
            let bookURL = promptLine("book-url")
            let tocURLRaw = promptLine("toc-url [optional]")
            let tocURL = tocURLRaw.isEmpty ? nil : tocURLRaw
            let flow = BookSourceFlowEngine()
            let result = try await flow.toc(source: source, bookUrl: bookURL, tocUrlOverride: tocURL)
            screen.outputLines = summarizeJSON(result)
        case .loginUI:
            let source = try requireSource(screen)
            let engine = SourceLoginEngine()
            let result = await engine.loadLoginRows(source: source)
            screen.outputLines = summarizeJSON(result)
        case .login:
            let source = try requireSource(screen)
            let raw = promptLine("form-json")
            let form = try decodeStringMap(raw)
            let engine = SourceLoginEngine()
            let result = await engine.executeLogin(source: source, formData: form)
            screen.outputLines = summarizeJSON(result)
        case .sourceActions:
            let source = try requireSource(screen)
            let engine = SourceLoginEngine()
            let result = await engine.loadSourceActionRows(source: source)
            screen.outputLines = summarizeJSON(result)
        case .runAction:
            let source = try requireSource(screen)
            let action = promptLine("action-js-or-url")
            let formRaw = promptLine("form-json [optional]")
            let form = formRaw.isEmpty ? [:] : try decodeStringMap(formRaw)
            let engine = SourceLoginEngine()
            let result = await engine.executeSourceAction(source: source, action: action, formData: form)
            screen.outputLines = summarizeJSON(result)
        case .state:
            let source = try requireSource(screen)
            let state = SourceRuntimeStateStore.shared.snapshot(sourceKey: source.getKey())
            screen.outputLines = summarizeJSON(state)
        case .clearState:
            let source = try requireSource(screen)
            SourceRuntimeStateStore.shared.clear(sourceKey: source.getKey())
            screen.outputLines = ["Cleared runtime state for \(source.getKey())"]
        case .quit:
            screen.outputLines = ["Press q to exit."]
        }
    }

    private static func drawInteractiveScreen(_ screen: CUIScreen) {
        print("\u{001B}[2J\u{001B}[H", terminator: "")
        let selected = screen.sources.indices.contains(screen.selectedSourceIndex)
            ? screen.sources[screen.selectedSourceIndex]
            : nil
        print("legado-cui interactive (curses-like)")
        print("source-input: \(screen.sourceInput.isEmpty ? "<empty>" : screen.sourceInput)")
        if let selected {
            print("selected source[\(screen.selectedSourceIndex)]: \(selected.bookSourceName) | key=\(selected.getKey())")
        } else {
            print("selected source: <none> (load sources first)")
        }
        print(String(repeating: "-", count: 80))
        for (index, item) in CUIMenu.allCases.enumerated() {
            let mark = index == screen.selectedMenu ? ">" : " "
            print("\(mark) \(item.label)")
        }
        print(String(repeating: "-", count: 80))
        for line in screen.outputLines.prefix(20) {
            print(line)
        }
        print(String(repeating: "-", count: 80))
        print("Keys: Up/Down move, Enter run, q quit")
    }

    private static func summarizeJSON<T: Encodable>(_ value: T) -> [String] {
        guard let text = try? prettyJSON(value) else {
            return ["<encode failed>"]
        }
        return Array(text.split(separator: "\n", omittingEmptySubsequences: false).prefix(80).map(String.init))
    }

    private static func sourceListLines(_ sources: [BookSource], selected: Int) -> [String] {
        guard !sources.isEmpty else { return ["No sources loaded."] }
        return sources.enumerated().map { index, source in
            let mark = index == selected ? "*" : " "
            return "\(mark) [\(index)] \(source.bookSourceName) key=\(source.getKey()) enabled=\(source.enabled)"
        }
    }

    private static func requireSource(_ screen: CUIScreen) throws -> BookSource {
        guard screen.sources.indices.contains(screen.selectedSourceIndex) else {
            throw CLIError.invalidData("No selected source. Use load/pick-source first.")
        }
        return screen.sources[screen.selectedSourceIndex]
    }

    private static func promptLine(_ text: String) -> String {
        FileHandle.standardOutput.write(Data("\(text): ".utf8))
        return readLine() ?? ""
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

private struct SourceSummary: Encodable {
    var index: Int
    var name: String
    var key: String
    var type: Int
    var enabled: Bool
}

private struct DebugAuthResponse: Encodable {
    var login: SourceLoginExecutionResult
    var action: SourceLoginExecutionResult?
    var stateBeforeDebug: SourceRuntimeState
    var stateAfterDebug: SourceRuntimeState
    var debug: BookSourceDebugResult
}

private struct CUIScreen {
    var sourceInput: String
    var sources: [BookSource] = []
    var selectedMenu: Int
    var selectedSourceIndex: Int
    var outputLines: [String]
}

private enum CUIMenu: Int, CaseIterable {
    case loadSources
    case listSources
    case pickSource
    case search
    case detail
    case toc
    case loginUI
    case login
    case sourceActions
    case runAction
    case state
    case clearState
    case quit

    var label: String {
        switch self {
        case .loadSources: return "Load sources (file/url/;multi)"
        case .listSources: return "List loaded sources"
        case .pickSource: return "Pick active source index"
        case .search: return "Search books"
        case .detail: return "Book detail"
        case .toc: return "TOC / chapters"
        case .loginUI: return "Show login UI rows"
        case .login: return "Execute login"
        case .sourceActions: return "List source actions"
        case .runAction: return "Run source action"
        case .state: return "Show runtime state"
        case .clearState: return "Clear runtime state"
        case .quit: return "Quit"
        }
    }
}

private enum CUIKey {
    case up
    case down
    case enter
    case quit
    case none
}

private func readKey() -> CUIKey {
    let first = readStdinByte()
    guard first >= 0 else { return .none }
    switch first {
    case 10, 13:
        return .enter
    case 113:
        return .quit
    case 27:
        let second = readStdinByte()
        let third = readStdinByte()
        if second == 91 && third == 65 { return .up }
        if second == 91 && third == 66 { return .down }
        return .none
    case 107:
        return .up
    case 106:
        return .down
    default:
        return .none
    }
}

private func readStdinByte() -> Int32 {
    var byte: UInt8 = 0
    let readCount = read(STDIN_FILENO, &byte, 1)
    guard readCount == 1 else { return -1 }
    return Int32(byte)
}

private final class RawTerminalMode {
    private var original = termios()
    private(set) var isRawEnabled = false

    init() throws {
        guard tcgetattr(STDIN_FILENO, &original) == 0 else {
            throw CLIError.invalidData("Failed to read terminal attributes.")
        }
        try enableRaw()
    }

    func enableRaw() throws {
        guard !isRawEnabled else { return }
        var raw = original
        cfmakeraw(&raw)
        guard tcsetattr(STDIN_FILENO, TCSAFLUSH, &raw) == 0 else {
            throw CLIError.invalidData("Failed to set raw terminal mode.")
        }
        isRawEnabled = true
    }

    func restore() {
        guard isRawEnabled else { return }
        var copy = original
        _ = tcsetattr(STDIN_FILENO, TCSAFLUSH, &copy)
        isRawEnabled = false
    }

    func hideCursor() {
        FileHandle.standardOutput.write(Data("\u{001B}[?25l".utf8))
    }

    func showCursor() {
        FileHandle.standardOutput.write(Data("\u{001B}[?25h".utf8))
    }
}
