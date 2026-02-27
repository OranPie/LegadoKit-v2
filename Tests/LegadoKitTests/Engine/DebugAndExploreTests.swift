import Testing
import Foundation
@testable import LegadoKit

@Suite("ExploreKinds Engine Tests")
struct ExploreKindsEngineTests {

    @Test func plainExploreKinds() async {
        var source = BookSource()
        source.bookSourceUrl = "https://source.example"
        source.exploreUrl = "Hot::https://example.com/hot&&New::https://example.com/new"

        let engine = ExploreKindsEngine()
        let kinds = await engine.exploreKinds(source: source)

        #expect(kinds.count == 2)
        #expect(kinds[0].title == "Hot")
        #expect(kinds[0].url == "https://example.com/hot")
        #expect(kinds[1].title == "New")
    }

    @Test func jsonExploreKinds() async {
        var source = BookSource()
        source.bookSourceUrl = "https://source.example"
        source.exploreUrl = """
        [{"title":"A","url":"https://example.com/a"},{"title":"B","url":"https://example.com/b"}]
        """

        let engine = ExploreKindsEngine()
        let kinds = await engine.exploreKinds(source: source)

        #expect(kinds.count == 2)
        #expect(kinds[0].title == "A")
        #expect(kinds[1].url == "https://example.com/b")
    }

    @Test func jsExploreKinds() async {
        var source = BookSource()
        source.bookSourceUrl = "https://source.example"
        source.exploreUrl = "@js:'X::https://example.com/x\\nY::https://example.com/y'"

        let engine = ExploreKindsEngine()
        let kinds = await engine.exploreKinds(source: source)

        #expect(kinds.count == 2)
        #expect(kinds[0].title == "X")
        #expect(kinds[1].title == "Y")
    }

    @Test func clearExploreKindsCacheDoesNotCrash() async {
        var source = BookSource()
        source.bookSourceUrl = "https://source.example"
        source.exploreUrl = "A::https://example.com/a"

        let engine = ExploreKindsEngine()
        _ = await engine.exploreKinds(source: source)
        await engine.clearExploreKindsCache(source: source)
        let kinds = await engine.exploreKinds(source: source)

        #expect(kinds.count == 1)
    }
}

@Suite("BookSource Debug Engine Tests")
struct BookSourceDebugEngineTests {

    @Test func searchModeRunsFullPipeline() async throws {
        let client = MockHTTPClient(responses: [
            "https://example.com/search?q=kw&page=1": .init(url: "https://example.com/search?q=kw&page=1", body: searchHTML),
            "https://example.com/book/1": .init(url: "https://example.com/book/1", body: infoHTML),
            "https://example.com/book/1/toc": .init(url: "https://example.com/book/1/toc", body: tocHTML),
            "https://example.com/book/1/ch1": .init(url: "https://example.com/book/1/ch1", body: contentHTML),
        ])
        let engine = BookSourceDebugEngine(httpClient: client)

        let result = await engine.run(source: makeSource(), key: "kw")

        #expect(result.mode == .search)
        #expect(result.success)
        #expect(result.searchBooks.count == 1)
        #expect(result.book?.name == "Book One")
        #expect(result.chapters.count == 1)
        #expect(result.content?.contains("Chapter Content") == true)
        #expect(result.rawSources.search?.contains("book-list") == true)
        #expect(result.rawSources.bookInfo?.contains("info-name") == true)
        #expect(result.rawSources.toc?.contains("chapter-list") == true)
        #expect(result.rawSources.content?.contains("chapter-content") == true)
        #expect(result.httpTraces.count == 4)
        #expect(result.stageDetails.contains { $0.stage == .search && $0.itemCount == 1 })
        #expect(result.stageDetails.contains { $0.stage == .content && $0.itemCount > 0 })
    }

    @Test func exploreModeRunsFullPipeline() async throws {
        let client = MockHTTPClient(responses: [
            "https://example.com/explore?page=1": .init(url: "https://example.com/explore?page=1", body: exploreHTML),
            "https://example.com/book/1": .init(url: "https://example.com/book/1", body: infoHTML),
            "https://example.com/book/1/toc": .init(url: "https://example.com/book/1/toc", body: tocHTML),
            "https://example.com/book/1/ch1": .init(url: "https://example.com/book/1/ch1", body: contentHTML),
        ])
        let engine = BookSourceDebugEngine(httpClient: client)

        let result = await engine.run(source: makeSource(), key: "cat::https://example.com/explore?page=1")

        #expect(result.mode == .explore)
        #expect(result.success)
        #expect(result.exploreBooks.count == 1)
        #expect(result.book?.bookUrl == "https://example.com/book/1")
        #expect(result.httpTraces.first?.stage == .explore)
    }

    @Test func absoluteUrlRunsInfoTocContent() async {
        let client = MockHTTPClient(responses: [
            "https://example.com/book/1": .init(url: "https://example.com/book/1", body: infoHTML),
            "https://example.com/book/1/toc": .init(url: "https://example.com/book/1/toc", body: tocHTML),
            "https://example.com/book/1/ch1": .init(url: "https://example.com/book/1/ch1", body: contentHTML),
        ])
        let engine = BookSourceDebugEngine(httpClient: client)

        let result = await engine.run(source: makeSource(), key: "https://example.com/book/1")

        #expect(result.mode == .bookInfo)
        #expect(result.success)
        #expect(result.rawSources.search == nil)
        #expect(result.rawSources.bookInfo != nil)
        #expect(result.rawSources.toc != nil)
        #expect(result.rawSources.content != nil)
    }

    @Test func tocPrefixRunsTocAndContent() async {
        let client = MockHTTPClient(responses: [
            "https://example.com/book/1/toc": .init(url: "https://example.com/book/1/toc", body: tocHTML),
            "https://example.com/book/1/ch1": .init(url: "https://example.com/book/1/ch1", body: contentHTML),
        ])
        let engine = BookSourceDebugEngine(httpClient: client)

        let result = await engine.run(source: makeSource(), key: "++https://example.com/book/1/toc")

        #expect(result.mode == .toc)
        #expect(result.success)
        #expect(result.rawSources.bookInfo == nil)
        #expect(result.rawSources.toc != nil)
        #expect(result.rawSources.content != nil)
    }

    @Test func contentPrefixRunsContentOnly() async {
        let client = MockHTTPClient(responses: [
            "https://example.com/book/1/ch1": .init(url: "https://example.com/book/1/ch1", body: contentHTML),
        ])
        let engine = BookSourceDebugEngine(httpClient: client)

        let result = await engine.run(source: makeSource(), key: "--https://example.com/book/1/ch1")

        #expect(result.mode == .content)
        #expect(result.success)
        #expect(result.rawSources.content != nil)
        #expect(result.rawSources.search == nil)
        #expect(result.rawSources.toc == nil)
    }

    @Test func debugFailureCaptured() async {
        let client = MockHTTPClient(responses: [
            "https://example.com/search?q=kw&page=1": .init(url: "https://example.com/search?q=kw&page=1", body: "<html></html>"),
        ])
        let engine = BookSourceDebugEngine(httpClient: client)

        let result = await engine.run(source: makeSource(), key: "kw")

        #expect(!result.success)
        #expect(result.failure != nil)
        #expect(result.events.contains { $0.stateCode == -1 })
    }
}

@Suite("WebBook Login Prefetch Tests")
struct WebBookLoginPrefetchTests {

    @Test func searchExecutesLoginWhenLoginInfoExists() async throws {
        let sourceKey = "https://login-prefetch.example"
        SourceRuntimeStateStore.shared.clear(sourceKey: sourceKey)
        SourceRuntimeAPI.putLoginInfo(sourceKey: sourceKey, info: "{\"u\":\"a\"}")

        var source = makeSource()
        source.bookSourceUrl = sourceKey
        source.loginUrl = """
        @js:
        function login() {
            source.setVariable('https://example.com/search?q=kw&page=1');
            return 'ok';
        }
        """
        source.searchUrl = "@js:source.getVariable()"

        let client = MockHTTPClient(responses: [
            "https://example.com/search?q=kw&page=1": .init(url: "https://example.com/search?q=kw&page=1", body: searchHTML),
        ])

        let webBook = WebBookEngine(httpClient: client)
        let books = try await webBook.searchBooks(source: source, keyword: "kw")
        let state = SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey)

        #expect(books.count == 1)
        #expect(state.sourceVariable == "https://example.com/search?q=kw&page=1")
        #expect(state.autoLoginAttempted == true)
        #expect(state.autoLoginSucceeded == true)
    }

    @Test func searchFailureUpdatesRuntimeErrorCode() async {
        let sourceKey = "https://login-prefetch-error.example"
        SourceRuntimeStateStore.shared.clear(sourceKey: sourceKey)

        var source = makeSource()
        source.bookSourceUrl = sourceKey
        source.searchUrl = "https://example.com/missing?q={{key}}"

        let webBook = WebBookEngine(httpClient: MockHTTPClient(responses: [:]))
        do {
            _ = try await webBook.searchBooks(source: source, keyword: "kw")
            #expect(Bool(false), "Expected search to fail for missing response")
        } catch {
            let state = SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey)
            #expect(state.lastErrorCode == "source_not_found")
        }
    }

    @Test func loginExecutionDoesNotClearExistingSourceVariable() async {
        let sourceKey = "https://login-preserve-source-var.example"
        SourceRuntimeStateStore.shared.set(
            sourceKey: sourceKey,
            state: SourceRuntimeState(sourceVariable: "{\"server\":\"https://example.com\"}")
        )

        var source = makeSource()
        source.bookSourceUrl = sourceKey
        source.loginUrl = """
        @js:
        function login() {
            return 'ok';
        }
        """

        let login = SourceLoginEngine()
        _ = await login.executeLogin(source: source, formData: ["u": "a"])
        let state = SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey)
        #expect(state.sourceVariable == "{\"server\":\"https://example.com\"}")
    }
}

@Suite("BookSource Flow Engine Tests")
struct BookSourceFlowEngineTests {

    @Test func searchFlowReturnsBooks() async throws {
        let client = MockHTTPClient(responses: [
            "https://example.com/search?q=kw&page=1": .init(url: "https://example.com/search?q=kw&page=1", body: searchHTML),
        ])
        let engine = BookSourceFlowEngine(httpClient: client)
        let books = try await engine.search(source: makeSource(), keyword: "kw", page: 1)
        #expect(books.count == 1)
        #expect(books[0].name == "Book One")
    }

    @Test func detailFlowReturnsBookInfo() async throws {
        let client = MockHTTPClient(responses: [
            "https://example.com/book/1": .init(url: "https://example.com/book/1", body: infoHTML),
        ])
        let engine = BookSourceFlowEngine(httpClient: client)
        let book = try await engine.detail(source: makeSource(), bookUrl: "https://example.com/book/1")
        #expect(book.name == "Book One")
        #expect(book.author == "Author A")
        #expect(book.tocUrl == "https://example.com/book/1/toc")
    }

    @Test func detailFlowInitRuleCanRewriteAnalyzeContent() async throws {
        let client = MockHTTPClient(responses: [
            "https://example.com/book/init": .init(url: "https://example.com/book/init", body: "{\"placeholder\":1}"),
        ])
        var source = makeSource()
        var info = source.ruleBookInfo ?? BookInfoRule()
        info.`init` = "<js>'{\"data\":{\"name\":\"Init Name\",\"author\":\"Init Author\",\"toc_url\":\"https://example.com/book/init/toc\"}}'</js>$.data"
        info.name = "$.name"
        info.author = "$.author"
        info.tocUrl = "$.toc_url"
        source.ruleBookInfo = info

        let engine = BookSourceFlowEngine(httpClient: client)
        let book = try await engine.detail(source: source, bookUrl: "https://example.com/book/init")

        #expect(book.name == "Init Name")
        #expect(book.author == "Init Author")
        #expect(book.tocUrl == "https://example.com/book/init/toc")
    }

    @Test func tocAndChaptersFlowReturnsChapterList() async throws {
        let client = MockHTTPClient(responses: [
            "https://example.com/book/1/toc": .init(url: "https://example.com/book/1/toc", body: tocHTML),
        ])
        let engine = BookSourceFlowEngine(httpClient: client)
        let toc = try await engine.toc(
            source: makeSource(),
            bookUrl: "https://example.com/book/1",
            tocUrlOverride: "https://example.com/book/1/toc"
        )
        let chapters = try await engine.chapters(
            source: makeSource(),
            bookUrl: "https://example.com/book/1",
            tocUrlOverride: "https://example.com/book/1/toc"
        )
        #expect(toc.count == 1)
        #expect(chapters.count == 1)
        #expect(toc[0].title == "Chapter 1")
    }
}

@Suite("Source Runtime State Store Tests")
struct SourceRuntimeStateStoreTests {

    @Test func snapshotAllAndReplaceAllRoundTrip() {
        let keyA = "https://state-a.example"
        let keyB = "https://state-b.example"
        let store = SourceRuntimeStateStore.shared
        let original = store.snapshotAll()

        store.replaceAll([
            keyA: SourceRuntimeState(sourceVariable: "va", loginInfo: "{\"u\":\"1\"}", kv: ["k1": "v1"]),
            keyB: SourceRuntimeState(sourceVariable: "vb", loginHeader: "{\"Cookie\":\"sid=1\"}", kv: ["k2": "v2"]),
        ])

        let snapshot = store.snapshotAll()
        #expect(snapshot[keyA]?.sourceVariable == "va")
        #expect(snapshot[keyA]?.kv["k1"] == "v1")
        #expect(snapshot[keyB]?.sourceVariable == "vb")
        #expect(snapshot[keyB]?.kv["k2"] == "v2")

        store.replaceAll(original)
    }
}

@Suite("Source Action Engine Tests")
struct SourceActionEngineTests {

    @Test func loadSourceActionRowsIncludesLoginUiAndSourceActions() async {
        var source = BookSource()
        source.bookSourceUrl = "https://source-actions.example"
        source.loginUi = """
        [{"name":"Login","type":"button","action":"login()"},{"name":"Email","type":"text"}]
        """
        source.sourceActions = """
        [{"name":"Refresh","type":"button","action":"setRefresh()"}]
        """

        let engine = SourceLoginEngine()
        let actions = await engine.loadSourceActionRows(source: source)

        #expect(actions.count == 2)
        #expect(actions.contains { $0.name == "Login" && $0.origin == "loginUi" })
        #expect(actions.contains { $0.name == "Refresh" && $0.origin == "sourceActions" })
    }

    @Test func executeSourceActionRunsJsAndPersistsState() async {
        let sourceKey = "https://source-action-state.example"
        SourceRuntimeStateStore.shared.clear(sourceKey: sourceKey)

        var source = BookSource()
        source.bookSourceUrl = sourceKey
        source.loginUrl = "@js:function helper(){}"

        let engine = SourceLoginEngine()
        let result = await engine.executeSourceAction(
            source: source,
            action: "java.put('k','v');source.setVariable('ok');'done';",
            formData: [:]
        )
        let state = SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey)

        #expect(result.success)
        #expect(state.kv["k"] == "v")
        #expect(state.sourceVariable == "ok")
    }
}

private actor MockHTTPClient: HTTPClientProtocol {
    private var responses: [String: StrResponse]

    init(responses: [String: StrResponse]) {
        self.responses = responses
    }

    func get(url: String, headers: [String: String]) async throws -> StrResponse {
        guard let response = responses[url] else {
            throw LegadoError.sourceNotFound(url: url)
        }
        return response
    }

    func post(url: String, headers: [String: String], body: String?, contentType: String?) async throws -> StrResponse {
        try await get(url: url, headers: headers)
    }

    func head(url: String, headers: [String: String]) async throws -> StrResponse {
        guard responses[url] != nil else {
            throw LegadoError.sourceNotFound(url: url)
        }
        return StrResponse(url: url, body: "", headers: [:], statusCode: 200)
    }
}

private func makeSource() -> BookSource {
    var source = BookSource()
    source.bookSourceUrl = "https://source.example"
    source.bookSourceName = "Source"
    source.searchUrl = "https://example.com/search?q={{key}}&page={{page}}"

    var search = SearchRule()
    search.bookList = "div.item"
    search.name = "a.name@text"
    search.author = "span.author@text"
    search.bookUrl = "a.name@href"
    source.ruleSearch = search

    var explore = ExploreRule()
    explore.bookList = "div.item"
    explore.name = "a.name@text"
    explore.author = "span.author@text"
    explore.bookUrl = "a.name@href"
    source.ruleExplore = explore

    var info = BookInfoRule()
    info.name = "h1.info-name@text"
    info.author = "span.info-author@text"
    info.tocUrl = "a.info-toc@href"
    source.ruleBookInfo = info

    var toc = TocRule()
    toc.chapterList = "li.chapter-item"
    toc.chapterName = "a.chapter-link@text"
    toc.chapterUrl = "a.chapter-link@href"
    source.ruleToc = toc

    var content = ContentRule()
    content.content = "div.chapter-content@text"
    source.ruleContent = content
    return source
}

private let searchHTML = """
<html><body><div class="book-list"><div class="item"><a class="name" href="https://example.com/book/1">Book One</a><span class="author">Author A</span></div></div></body></html>
"""

private let exploreHTML = """
<html><body><div class="item"><a class="name" href="https://example.com/book/1">Book One</a><span class="author">Author A</span></div></body></html>
"""

private let infoHTML = """
<html><body><h1 class="info-name">Book One</h1><span class="info-author">Author A</span><a class="info-toc" href="https://example.com/book/1/toc">TOC</a></body></html>
"""

private let tocHTML = """
<html><body><ul class="chapter-list"><li class="chapter-item"><a class="chapter-link" href="https://example.com/book/1/ch1">Chapter 1</a></li></ul></body></html>
"""

private let contentHTML = """
<html><body><div class="chapter-content">Chapter Content</div></body></html>
"""
