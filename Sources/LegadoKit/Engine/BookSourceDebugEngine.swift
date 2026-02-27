import Foundation

public enum BookSourceDebugMode: String, Sendable, Codable {
    case search
    case explore
    case bookInfo
    case toc
    case content
}

public enum BookSourceDebugStage: String, Sendable, Codable {
    case system
    case search
    case explore
    case bookInfo
    case toc
    case content
}

public struct BookSourceDebugEvent: Sendable, Codable {
    public var stage: BookSourceDebugStage
    public var message: String
    public var elapsedMs: Int64
    public var stateCode: Int?

    public init(stage: BookSourceDebugStage, message: String, elapsedMs: Int64, stateCode: Int? = nil) {
        self.stage = stage
        self.message = message
        self.elapsedMs = elapsedMs
        self.stateCode = stateCode
    }
}

public struct BookSourceDebugRawSources: Sendable, Codable {
    public var search: String? = nil
    public var explore: String? = nil
    public var bookInfo: String? = nil
    public var toc: String? = nil
    public var content: String? = nil

    public init() {}
}

public struct BookSourceDebugHTTPTrace: Sendable, Codable {
    public var stage: BookSourceDebugStage
    public var method: String
    public var requestURL: String
    public var responseURL: String
    public var statusCode: Int
    public var requestHeaders: [String: String]
    public var responseHeaders: [String: String]
    public var bodyLength: Int
    public var bodyPreview: String

    public init(stage: BookSourceDebugStage,
                method: String,
                requestURL: String,
                responseURL: String,
                statusCode: Int,
                requestHeaders: [String: String],
                responseHeaders: [String: String],
                bodyLength: Int,
                bodyPreview: String) {
        self.stage = stage
        self.method = method
        self.requestURL = requestURL
        self.responseURL = responseURL
        self.statusCode = statusCode
        self.requestHeaders = requestHeaders
        self.responseHeaders = responseHeaders
        self.bodyLength = bodyLength
        self.bodyPreview = bodyPreview
    }
}

public struct BookSourceDebugStageDetail: Sendable, Codable {
    public var stage: BookSourceDebugStage
    public var itemCount: Int
    public var sample: String?

    public init(stage: BookSourceDebugStage, itemCount: Int, sample: String? = nil) {
        self.stage = stage
        self.itemCount = itemCount
        self.sample = sample
    }
}

public struct BookSourceDebugInteractionState: Sendable, Codable {
    public var sourceVariable: String
    public var hasLoginInfo: Bool
    public var hasLoginHeader: Bool
    public var kvKeys: [String]

    public init(sourceVariable: String = "",
                hasLoginInfo: Bool = false,
                hasLoginHeader: Bool = false,
                kvKeys: [String] = []) {
        self.sourceVariable = sourceVariable
        self.hasLoginInfo = hasLoginInfo
        self.hasLoginHeader = hasLoginHeader
        self.kvKeys = kvKeys
    }
}

public struct BookSourceDebugResult: Sendable, Codable {
    public var mode: BookSourceDebugMode
    public var key: String
    public var success: Bool
    public var failure: String?
    public var errorCode: String?
    public var autoLoginAttempted: Bool
    public var autoLoginSucceeded: Bool?
    public var events: [BookSourceDebugEvent]
    public var rawSources: BookSourceDebugRawSources
    public var httpTraces: [BookSourceDebugHTTPTrace]
    public var stageDetails: [BookSourceDebugStageDetail]
    public var interactionState: BookSourceDebugInteractionState?
    public var searchBooks: [SearchBook]
    public var exploreBooks: [SearchBook]
    public var book: Book?
    public var chapters: [BookChapter]
    public var content: String?

    public init(mode: BookSourceDebugMode, key: String) {
        self.mode = mode
        self.key = key
        self.success = true
        self.failure = nil
        self.errorCode = nil
        self.autoLoginAttempted = false
        self.autoLoginSucceeded = nil
        self.events = []
        self.rawSources = BookSourceDebugRawSources()
        self.httpTraces = []
        self.stageDetails = []
        self.interactionState = nil
        self.searchBooks = []
        self.exploreBooks = []
        self.book = nil
        self.chapters = []
        self.content = nil
    }
}

/// Headless debug runner that mirrors Legado's debug-source workflow.
public actor BookSourceDebugEngine {
    private let httpClient: HTTPClientProtocol

    public init(httpClient: HTTPClientProtocol = URLSessionHTTPClient.shared) {
        self.httpClient = httpClient
    }

    // MARK: - Public API

    public func run(source: BookSource, key: String) async -> BookSourceDebugResult {
        let mode = detectMode(for: key)
        let startTime = Date()
        var result = BookSourceDebugResult(mode: mode, key: key)

        let traceClient = DebugTraceHTTPClient(base: httpClient)
        let webBook = WebBookEngine(httpClient: traceClient)

        do {
            switch mode {
            case .search:
                try await runSearchFlow(source: source, key: key, webBook: webBook, traceClient: traceClient, startTime: startTime, result: &result)
            case .explore:
                try await runExploreFlow(source: source, key: key, webBook: webBook, traceClient: traceClient, startTime: startTime, result: &result)
            case .bookInfo:
                try await runBookInfoFlow(source: source, key: key, webBook: webBook, traceClient: traceClient, startTime: startTime, result: &result)
            case .toc:
                try await runTocFlow(source: source, key: key, webBook: webBook, traceClient: traceClient, startTime: startTime, result: &result)
            case .content:
                try await runContentFlow(source: source, key: key, webBook: webBook, traceClient: traceClient, startTime: startTime, result: &result)
            }
        } catch {
            result.success = false
            result.failure = error.localizedDescription
            result.errorCode = classify(error)
            appendEvent(to: &result, stage: .system, message: error.localizedDescription, startTime: startTime, stateCode: -1)
        }

        result.rawSources = await traceClient.snapshot()
        result.httpTraces = await traceClient.snapshotTraces()
        let runtime = SourceRuntimeStateStore.shared.snapshot(sourceKey: source.getKey())
        result.interactionState = BookSourceDebugInteractionState(
            sourceVariable: runtime.sourceVariable,
            hasLoginInfo: !runtime.loginInfo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            hasLoginHeader: !runtime.loginHeader.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            kvKeys: runtime.kv.keys.sorted()
        )
        result.autoLoginAttempted = runtime.autoLoginAttempted ?? false
        result.autoLoginSucceeded = runtime.autoLoginSucceeded
        if result.errorCode == nil, !runtime.lastErrorCode.isEmpty {
            result.errorCode = runtime.lastErrorCode
        }
        return result
    }

    public func detectMode(for key: String) -> BookSourceDebugMode {
        if NetworkUtils.isUrl(key) {
            return .bookInfo
        }
        if key.contains("::") {
            return .explore
        }
        if key.hasPrefix("++") {
            return .toc
        }
        if key.hasPrefix("--") {
            return .content
        }
        return .search
    }

    // MARK: - Flows

    private func runSearchFlow(
        source: BookSource,
        key: String,
        webBook: WebBookEngine,
        traceClient: DebugTraceHTTPClient,
        startTime: Date,
        result: inout BookSourceDebugResult
    ) async throws {
        appendEvent(to: &result, stage: .search, message: "Start search: \(key)", startTime: startTime)
        await traceClient.setStage(.search)
        let books = try await webBook.searchBooks(source: source, keyword: key, page: 1)
        result.searchBooks = books
        result.stageDetails.append(BookSourceDebugStageDetail(
            stage: .search,
            itemCount: books.count,
            sample: books.first.map { "\($0.name) | \($0.bookUrl)" }
        ))
        appendEvent(to: &result, stage: .search, message: "Search books: \(books.count)", startTime: startTime, stateCode: 10)

        guard let first = books.first else {
            throw LegadoError.invalidData
        }

        var book = mapToBook(first)
        try await runBookInfoThenTocContent(
            source: source,
            book: &book,
            webBook: webBook,
            traceClient: traceClient,
            startTime: startTime,
            result: &result
        )
    }

    private func runExploreFlow(
        source: BookSource,
        key: String,
        webBook: WebBookEngine,
        traceClient: DebugTraceHTTPClient,
        startTime: Date,
        result: inout BookSourceDebugResult
    ) async throws {
        let url = extractExploreURL(from: key)
        appendEvent(to: &result, stage: .explore, message: "Start explore: \(url)", startTime: startTime)
        await traceClient.setStage(.explore)
        let books = try await webBook.exploreBooks(source: source, url: url, page: 1)
        result.exploreBooks = books
        result.stageDetails.append(BookSourceDebugStageDetail(
            stage: .explore,
            itemCount: books.count,
            sample: books.first.map { "\($0.name) | \($0.bookUrl)" }
        ))
        appendEvent(to: &result, stage: .explore, message: "Explore books: \(books.count)", startTime: startTime, stateCode: 10)

        guard let first = books.first else {
            throw LegadoError.invalidData
        }

        var book = mapToBook(first)
        try await runBookInfoThenTocContent(
            source: source,
            book: &book,
            webBook: webBook,
            traceClient: traceClient,
            startTime: startTime,
            result: &result
        )
    }

    private func runBookInfoFlow(
        source: BookSource,
        key: String,
        webBook: WebBookEngine,
        traceClient: DebugTraceHTTPClient,
        startTime: Date,
        result: inout BookSourceDebugResult
    ) async throws {
        var book = Book()
        book.origin = source.bookSourceUrl
        book.originName = source.bookSourceName
        book.type = source.bookSourceType
        book.bookUrl = key
        appendEvent(to: &result, stage: .bookInfo, message: "Start book info: \(key)", startTime: startTime)

        try await runBookInfoThenTocContent(
            source: source,
            book: &book,
            webBook: webBook,
            traceClient: traceClient,
            startTime: startTime,
            result: &result
        )
    }

    private func runTocFlow(
        source: BookSource,
        key: String,
        webBook: WebBookEngine,
        traceClient: DebugTraceHTTPClient,
        startTime: Date,
        result: inout BookSourceDebugResult
    ) async throws {
        let tocURL = String(key.dropFirst(2))
        appendEvent(to: &result, stage: .toc, message: "Start toc: \(tocURL)", startTime: startTime)

        var book = Book()
        book.origin = source.bookSourceUrl
        book.originName = source.bookSourceName
        book.type = source.bookSourceType
        book.bookUrl = tocURL
        book.tocUrl = tocURL

        await traceClient.setStage(.toc)
        let chapters = try await webBook.getChapterList(source: source, book: book)
        result.book = book
        result.chapters = chapters
        result.stageDetails.append(BookSourceDebugStageDetail(
            stage: .toc,
            itemCount: chapters.count,
            sample: chapters.first.map { "\($0.title) | \($0.url)" }
        ))
        appendEvent(to: &result, stage: .toc, message: "Chapter count: \(chapters.count)", startTime: startTime, stateCode: 30)

        guard let firstChapter = chapters.first else {
            throw LegadoError.emptyToc(bookUrl: book.bookUrl)
        }

        await traceClient.setStage(.content)
        let nextChapterURL = chapters.count > 1 ? chapters[1].url : nil
        var chapterForContent = firstChapter
        if chapterForContent.url.isEmpty {
            chapterForContent.url = tocURL
        }
        let content = try await webBook.getContent(source: source, book: book, chapter: chapterForContent)
        result.content = content
        result.stageDetails.append(BookSourceDebugStageDetail(
            stage: .content,
            itemCount: content.count,
            sample: sample(content)
        ))
        appendEvent(to: &result, stage: .content, message: "Content parsed", startTime: startTime, stateCode: 40)

        if nextChapterURL != nil {
            appendEvent(to: &result, stage: .content, message: "Next chapter exists", startTime: startTime)
        }
    }

    private func runContentFlow(
        source: BookSource,
        key: String,
        webBook: WebBookEngine,
        traceClient: DebugTraceHTTPClient,
        startTime: Date,
        result: inout BookSourceDebugResult
    ) async throws {
        let contentURL = String(key.dropFirst(2))
        appendEvent(to: &result, stage: .content, message: "Start content: \(contentURL)", startTime: startTime)

        var book = Book()
        book.origin = source.bookSourceUrl
        book.originName = source.bookSourceName
        book.type = source.bookSourceType
        book.bookUrl = contentURL
        result.book = book

        var chapter = BookChapter()
        chapter.bookUrl = book.bookUrl
        chapter.title = "Debug"
        chapter.url = contentURL
        chapter.index = 0
        result.chapters = [chapter]

        await traceClient.setStage(.content)
        let content = try await webBook.getContent(source: source, book: book, chapter: chapter)
        result.content = content
        result.stageDetails.append(BookSourceDebugStageDetail(
            stage: .content,
            itemCount: content.count,
            sample: sample(content)
        ))
        appendEvent(to: &result, stage: .content, message: "Content parsed", startTime: startTime, stateCode: 40)
    }

    private func runBookInfoThenTocContent(
        source: BookSource,
        book: inout Book,
        webBook: WebBookEngine,
        traceClient: DebugTraceHTTPClient,
        startTime: Date,
        result: inout BookSourceDebugResult
    ) async throws {
        await traceClient.setStage(.bookInfo)
        try await webBook.getBookInfo(source: source, book: &book)
        result.book = book
        result.stageDetails.append(BookSourceDebugStageDetail(
            stage: .bookInfo,
            itemCount: 1,
            sample: "\(book.name) | \(book.bookUrl)"
        ))
        appendEvent(to: &result, stage: .bookInfo, message: "Book info parsed", startTime: startTime, stateCode: 20)

        await traceClient.setStage(.toc)
        let chapters = try await webBook.getChapterList(source: source, book: book)
        result.chapters = chapters
        result.stageDetails.append(BookSourceDebugStageDetail(
            stage: .toc,
            itemCount: chapters.count,
            sample: chapters.first.map { "\($0.title) | \($0.url)" }
        ))
        appendEvent(to: &result, stage: .toc, message: "Chapter count: \(chapters.count)", startTime: startTime, stateCode: 30)

        guard let firstChapter = chapters.first else {
            throw LegadoError.emptyToc(bookUrl: book.bookUrl)
        }

        await traceClient.setStage(.content)
        let content = try await webBook.getContent(source: source, book: book, chapter: firstChapter)
        result.content = content
        result.stageDetails.append(BookSourceDebugStageDetail(
            stage: .content,
            itemCount: content.count,
            sample: sample(content)
        ))
        appendEvent(to: &result, stage: .content, message: "Content parsed", startTime: startTime, stateCode: 40)
    }

    // MARK: - Helpers

    private func appendEvent(
        to result: inout BookSourceDebugResult,
        stage: BookSourceDebugStage,
        message: String,
        startTime: Date,
        stateCode: Int? = nil
    ) {
        let elapsedMs = Int64(Date().timeIntervalSince(startTime) * 1000)
        result.events.append(BookSourceDebugEvent(stage: stage, message: message, elapsedMs: elapsedMs, stateCode: stateCode))
    }

    private func mapToBook(_ searchBook: SearchBook) -> Book {
        var book = Book()
        book.bookUrl = searchBook.bookUrl
        book.tocUrl = searchBook.tocUrl
        book.origin = searchBook.origin
        book.originName = searchBook.originName
        book.type = searchBook.type
        book.name = searchBook.name
        book.author = searchBook.author
        book.kind = searchBook.kind
        book.coverUrl = searchBook.coverUrl
        book.intro = searchBook.intro
        book.wordCount = searchBook.wordCount
        book.latestChapterTitle = searchBook.latestChapterTitle
        book.originOrder = searchBook.originOrder
        return book
    }

    private func extractExploreURL(from key: String) -> String {
        if let range = key.range(of: "::") {
            return String(key[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return key.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func sample(_ text: String, maxLength: Int = 120) -> String {
        let compact = text
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if compact.count <= maxLength { return compact }
        return String(compact.prefix(maxLength)) + "..."
    }

    private func classify(_ error: Error) -> String {
        if let legadoError = error as? LegadoError {
            switch legadoError {
            case .emptyToc:
                return "empty_toc"
            case .emptyContent:
                return "empty_content"
            case .networkError:
                return "network_error"
            case .jsError:
                return "js_bridge_error"
            case .ruleParseError:
                return "rule_parse_error"
            default:
                return "flow_error"
            }
        }
        return "flow_error"
    }
}

// MARK: - Debug Trace HTTP Client

private actor DebugTraceHTTPClient: HTTPClientProtocol {
    private let base: HTTPClientProtocol
    private var stage: BookSourceDebugStage = .system
    private var rawSources = BookSourceDebugRawSources()
    private var traces: [BookSourceDebugHTTPTrace] = []

    init(base: HTTPClientProtocol) {
        self.base = base
    }

    func setStage(_ stage: BookSourceDebugStage) {
        self.stage = stage
    }

    func snapshot() -> BookSourceDebugRawSources {
        return rawSources
    }

    func snapshotTraces() -> [BookSourceDebugHTTPTrace] {
        return traces
    }

    func get(url: String, headers: [String: String]) async throws -> StrResponse {
        let response = try await base.get(url: url, headers: headers)
        capture(method: "GET", requestURL: url, requestHeaders: headers, response: response)
        return response
    }

    func post(url: String, headers: [String: String], body: String?, contentType: String?) async throws -> StrResponse {
        let response = try await base.post(url: url, headers: headers, body: body, contentType: contentType)
        var requestHeaders = headers
        if let contentType {
            requestHeaders["Content-Type"] = contentType
        }
        capture(method: "POST", requestURL: url, requestHeaders: requestHeaders, response: response)
        return response
    }

    func head(url: String, headers: [String: String]) async throws -> StrResponse {
        let response = try await base.head(url: url, headers: headers)
        capture(method: "HEAD", requestURL: url, requestHeaders: headers, response: response)
        return response
    }

    private func capture(method: String,
                         requestURL: String,
                         requestHeaders: [String: String],
                         response: StrResponse) {
        switch stage {
        case .search:
            rawSources.search = response.body
        case .explore:
            rawSources.explore = response.body
            rawSources.search = response.body
        case .bookInfo:
            rawSources.bookInfo = response.body
        case .toc:
            rawSources.toc = response.body
        case .content:
            rawSources.content = response.body
        case .system:
            break
        }

        traces.append(BookSourceDebugHTTPTrace(
            stage: stage,
            method: method,
            requestURL: requestURL,
            responseURL: response.url,
            statusCode: response.statusCode,
            requestHeaders: requestHeaders,
            responseHeaders: response.headers,
            bodyLength: response.body.count,
            bodyPreview: Self.preview(response.body)
        ))
    }

    private static func preview(_ body: String, maxLength: Int = 220) -> String {
        let compact = body
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if compact.count <= maxLength { return compact }
        return String(compact.prefix(maxLength)) + "..."
    }
}
