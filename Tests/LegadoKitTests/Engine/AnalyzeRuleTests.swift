import Testing
import Foundation
@testable import LegadoKit

@Suite("AnalyzeRule Integration Tests")
struct AnalyzeRuleTests {

    let html = """
    <html><body>
    <div class="book-list">
        <div class="item">
            <h3>Book One</h3>
            <span class="author">Author A</span>
            <a href="/book/1">Detail</a>
        </div>
        <div class="item">
            <h3>Book Two</h3>
            <span class="author">Author B</span>
            <a href="/book/2">Detail</a>
        </div>
    </div>
    </body></html>
    """

    let json = """
    {"data":[
        {"name":"Book One","author":"Author A","url":"/book/1"},
        {"name":"Book Two","author":"Author B","url":"/book/2"}
    ]}
    """

    // MARK: - CSS Mode

    @Test func cssGetString() {
        let rule = AnalyzeRule()
        rule.setContent(html, baseUrl: "https://example.com")
        let result = rule.getString("h3@text")
        #expect(result.contains("Book One"))
    }

    @Test func cssGetElements() {
        let rule = AnalyzeRule()
        rule.setContent(html)
        let elements = rule.getElements("div.item")
        #expect(elements.count == 2)
    }

    @Test func cssGetStringList() {
        let rule = AnalyzeRule()
        rule.setContent(html)
        let list = rule.getStringList("h3@text")
        #expect(list?.count == 2)
        #expect(list?[0] == "Book One")
    }

    // MARK: - JSON Mode

    @Test func jsonGetString() {
        let rule = AnalyzeRule()
        rule.setContent(json)
        let result = rule.getString("$.data[0].name")
        #expect(result == "Book One")
    }

    @Test func jsonGetStringList() {
        let rule = AnalyzeRule()
        rule.setContent(json)
        let list = rule.getStringList("$.data[*].name")
        #expect(list?.count == 2)
        #expect(list?[1] == "Book Two")
    }

    @Test func jsonGetElements() {
        let rule = AnalyzeRule()
        rule.setContent(json)
        let elements = rule.getElements("$.data[*]")
        #expect(elements.count == 2)
    }

    @Test func jsonAutoDetect() {
        let rule = AnalyzeRule()
        rule.setContent(json)
        // Should auto-detect JSON mode
        let result = rule.getString("$.data[0].author")
        #expect(result == "Author A")
    }

    // MARK: - URL Resolution

    @Test func urlResolution() {
        let rule = AnalyzeRule()
        rule.setContent(html, baseUrl: "https://example.com/page/")
        let result = rule.getString("a@href", isUrl: true)
        #expect(result.hasPrefix("https://example.com"))
    }

    // MARK: - Regex Replacement (##)

    @Test func hashRegexReplacement() {
        let rule = AnalyzeRule()
        rule.setContent(html)
        // First verify what CSS returns without replacement
        _ = rule.getString("h3@text")
        // Then test with replacement
        let result = rule.getString("h3@text##Book ##Novel ")
        // "Book One\nBook Two" → "Novel One\nNovel Two"
        #expect(result.contains("Novel"))
    }

    // MARK: - JS Library

    @Test func jsLibIsLoadedForAnalyzeRule() {
        var source = BookSource()
        source.jsLib = "function legado_make(v){ return 'lib-' + v; }"
        let rule = AnalyzeRule(source: source)
        rule.setContent("ignored")

        let result = rule.getString("@js:legado_make('ok')")
        #expect(result == "lib-ok")
    }

    @Test func jsBridgeSourceAndJavaState() {
        SourceRuntimeStateStore.shared.clear(sourceKey: "https://source.example")
        var source = BookSource()
        source.bookSourceUrl = "https://source.example"
        source.bookSourceName = "Source"
        let rule = AnalyzeRule(source: source)
        rule.setContent("ignored")

        _ = rule.getString("@js:source.setVariable('v1'); java.put('k','x'); 'ok'")
        let sourceVar = rule.getString("@js:source.getVariable()")
        let javaValue = rule.getString("@js:java.get('k')")
        let sourceKey = rule.getString("@js:source.getKey()")

        #expect(sourceVar == "v1")
        #expect(javaValue == "x")
        #expect(sourceKey == "https://source.example")
    }

    @Test func jsBridgeLoginHeaderHelpers() {
        SourceRuntimeStateStore.shared.clear(sourceKey: "https://source-header.example")
        var source = BookSource()
        source.bookSourceUrl = "https://source-header.example"
        source.bookSourceName = "Source Header"

        let rule = AnalyzeRule(source: source)
        rule.setContent("ignored")
        _ = rule.getString("@js:source.putLoginHeader('{\"Cookie\":\"sid=1\"}')")
        let cookie = rule.getString("@js:source.getLoginHeaderMap().Cookie")
        _ = rule.getString("@js:source.removeLoginHeader()")
        let headerAfterRemove = rule.getString("@js:source.getLoginHeader()")

        #expect(cookie == "sid=1")
        #expect(headerAfterRemove.isEmpty)
    }

    @Test func loginUrlHelperFunctionsAreAvailableInRules() {
        SourceRuntimeStateStore.shared.clear(sourceKey: "https://helper-scope.example")
        var source = BookSource()
        source.bookSourceUrl = "https://helper-scope.example"
        source.loginUrl = """
        function helperPickServer() {
            return "https://helper.example";
        }
        """

        let rule = AnalyzeRule(source: source)
        rule.setContent("ignored")

        let out = rule.getString("@js:helperPickServer()")
        #expect(out == "https://helper.example")
    }

    @Test func cookieMapPersistsAcrossRuleEvaluations() {
        let sourceKey = "https://cookie-persist.example"
        SourceRuntimeStateStore.shared.clear(sourceKey: sourceKey)
        var source = BookSource()
        source.bookSourceUrl = sourceKey

        let writer = AnalyzeRule(source: source)
        writer.setContent("ignored")
        _ = writer.getString("@js:cookie.setCookie('https://cookie.example', 'qttoken=abc;deviceId=d1'); 'ok'")

        let reader = AnalyzeRule(source: source)
        reader.setContent("ignored")
        let cookie = reader.getString("@js:cookie.getCookie('https://cookie.example')")
        let token = reader.getString("@js:cookie.getKey('https://cookie.example', 'qttoken')")
        #expect(cookie.contains("qttoken=abc"))
        #expect(token == "abc")
    }

    @Test func jsLibIsLoadedForAnalyzeUrl() {
        var source = BookSource()
        source.jsLib = "function make_url(){ return 'https://example.com/search?q=swift'; }"

        let analyzeUrl = AnalyzeUrl(
            ruleUrl: "@js:make_url()",
            source: source
        )

        #expect(analyzeUrl.url == "https://example.com/search?q=swift")
    }

    @Test func jsLibMapDataUrlIsResolved() {
        var source = BookSource()
        source.jsLib = "{\"lib\":\"data:text/javascript,function%20lib_map_fn()%7Breturn%20'map-ok'%3B%7D\"}"
        let rule = AnalyzeRule(source: source)
        rule.setContent("ignored")
        let result = rule.getString("@js:lib_map_fn()")
        #expect(result == "map-ok")
    }

    @Test func analyzeUrlMergesRuntimeLoginHeader() {
        SourceRuntimeStateStore.shared.set(
            sourceKey: "https://header-merge.example",
            state: SourceRuntimeState(loginHeader: "{\"Cookie\":\"sid=abc\"}")
        )
        var source = BookSource()
        source.bookSourceUrl = "https://header-merge.example"
        source.header = "{\"User-Agent\":\"ua\"}"
        let analyzeUrl = AnalyzeUrl(
            ruleUrl: "https://example.com",
            source: source
        )
        #expect(analyzeUrl.headerMap["User-Agent"] == "ua")
        #expect(analyzeUrl.headerMap["Cookie"] == "sid=abc")
    }

    @Test func analyzeUrlParsesTimeoutOptions() {
        let analyzeUrl = AnalyzeUrl(
            ruleUrl: "https://example.com,{\"readTimeout\":1234,\"callTimeout\":5678}"
        )
        #expect(analyzeUrl.readTimeout == 1234)
        #expect(analyzeUrl.callTimeout == 5678)
    }

    @Test func analyzeUrlEncodesGetQueryWithCharsetRules() async throws {
        let client = CaptureHTTPClient()
        let analyzeUrl = AnalyzeUrl(
            ruleUrl: "https://example.com/search?q=a b&k=1+2,{\"charset\":\"utf-8\"}"
        )
        _ = try await analyzeUrl.getStrResponse(httpClient: client)
        let captured = await client.snapshot()
        #expect(captured.url == "https://example.com/search?q=a%20b&k=1%2B2")
        #expect(captured.method == "GET")
    }

    @Test func analyzeUrlEncodesPostFormBodyWithCharsetRules() async throws {
        let client = CaptureHTTPClient()
        let analyzeUrl = AnalyzeUrl(
            ruleUrl: "https://example.com/post,{\"method\":\"POST\",\"body\":\"a b=1+2\",\"charset\":\"utf-8\"}"
        )
        _ = try await analyzeUrl.getStrResponse(httpClient: client)
        let captured = await client.snapshot()
        #expect(captured.method == "POST")
        #expect(captured.body == "a+b=1%2B2")
    }

    @Test func analyzeUrlDoesNotDoubleEncodeGetQuery() async throws {
        let client = CaptureHTTPClient()
        let analyzeUrl = AnalyzeUrl(
            ruleUrl: "https://example.com/search?q=a%20b&token=abc%2B123,{\"charset\":\"utf-8\"}"
        )
        _ = try await analyzeUrl.getStrResponse(httpClient: client)
        let captured = await client.snapshot()
        #expect(captured.url == "https://example.com/search?q=a%20b&token=abc%2B123")
    }

    @Test func analyzeUrlDoesNotDoubleEncodePostBody() async throws {
        let client = CaptureHTTPClient()
        let analyzeUrl = AnalyzeUrl(
            ruleUrl: "https://example.com/post,{\"method\":\"POST\",\"body\":\"k=a%20b&token=abc%2B123\",\"charset\":\"utf-8\"}"
        )
        _ = try await analyzeUrl.getStrResponse(httpClient: client)
        let captured = await client.snapshot()
        #expect(captured.body == "k=a+b&token=abc%2B123")
    }

    @Test func analyzeUrlTracksOptionDecodeFailuresAndUnsupportedKeys() {
        let analyzeUrl = AnalyzeUrl(
            ruleUrl: "https://example.com,{\"method\":\"POST\",\"foo\":\"bar\","
        )
        #expect(analyzeUrl.optionDecodeFailed)
        #expect(analyzeUrl.unsupportedOptionKeys.isEmpty)

        let analyzeUrl2 = AnalyzeUrl(
            ruleUrl: "https://example.com,{\"method\":\"POST\",\"foo\":\"bar\"}"
        )
        #expect(!analyzeUrl2.optionDecodeFailed)
        #expect(analyzeUrl2.unsupportedOptionKeys == ["foo"])
    }

    @Test func analyzeUrlDecodesDataUrlBody() async throws {
        let analyzeUrl = AnalyzeUrl(
            ruleUrl: "data:;base64,eyJrZXkiOiJ2YWx1ZSJ9"
        )
        let response = try await analyzeUrl.getStrResponse()
        #expect(response.body == "{\"key\":\"value\"}")
    }

    @Test func analyzeUrlReturnsHexBodyForTypedDataUrl() async throws {
        let analyzeUrl = AnalyzeUrl(
            ruleUrl: "data:;base64,eyJrZXkiOiJ2YWx1ZSJ9,{\"type\":\"qingtian3\"}"
        )
        let response = try await analyzeUrl.getStrResponse()
        #expect(response.body == "7b226b6579223a2276616c7565227d")
    }

    @Test func analyzeUrlSupportsJsHeaderRule() {
        var source = BookSource()
        source.bookSourceUrl = "https://header-js.example"
        source.header = "@js:'{\"X-Test\":\"ok\",\"User-Agent\":\"ua-js\"}'"
        let analyzeUrl = AnalyzeUrl(ruleUrl: "https://example.com", source: source)
        #expect(analyzeUrl.headerMap["X-Test"] == "ok")
        #expect(analyzeUrl.headerMap["User-Agent"] == "ua-js")
    }

    @Test func analyzeUrlJsDoesNotExposeBookBridgeByDefault() {
        let analyzeUrl = AnalyzeUrl(
            ruleUrl: "https://example.com/path,{\"js\":\"book ? 'https://example.com/a' : 'https://example.com/b'\"}"
        )
        #expect(analyzeUrl.url == "https://example.com/b")
    }

    @Test func analyzeUrlMergesRuntimeCookieForRequest() async throws {
        let sourceKey = "https://cookie-merge.example"
        SourceRuntimeStateStore.shared.set(
            sourceKey: sourceKey,
            state: SourceRuntimeState(cookieMap: [
                "https://cookie-host.example": "qttoken=abc; deviceId=d1",
            ])
        )
        var source = BookSource()
        source.bookSourceUrl = sourceKey

        let client = CaptureHTTPClient()
        let analyzeUrl = AnalyzeUrl(
            ruleUrl: "https://cookie-host.example/path",
            source: source
        )
        _ = try await analyzeUrl.getStrResponse(httpClient: client)
        let captured = await client.snapshot()
        #expect(captured.headers["Cookie"]?.contains("qttoken=abc") == true)
    }

    @Test func analyzeUrlPersistsSetCookieHeaderToRuntimeState() async throws {
        let sourceKey = "https://cookie-persist-header.example"
        SourceRuntimeStateStore.shared.clear(sourceKey: sourceKey)
        var source = BookSource()
        source.bookSourceUrl = sourceKey

        let client = CaptureHTTPClient()
        await client.setResponseHeaders(["Set-Cookie": "sid=abc; Path=/; HttpOnly"])
        let analyzeUrl = AnalyzeUrl(
            ruleUrl: "https://cookie-save.example/path",
            source: source
        )
        _ = try await analyzeUrl.getStrResponse(httpClient: client)

        let runtime = SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey)
        #expect(runtime.cookieMap["https://cookie-save.example/path"]?.contains("sid=abc") == true)
    }

    @Test func javaGetCookieReadsFromLoginHeader() {
        SourceRuntimeStateStore.shared.set(
            sourceKey: "https://cookie.example",
            state: SourceRuntimeState(loginHeader: "{\"Cookie\":\"sid=abc; token=1\"}")
        )
        var source = BookSource()
        source.bookSourceUrl = "https://cookie.example"
        let rule = AnalyzeRule(source: source)
        rule.setContent("ignored")
        let cookie = rule.getString("@js:java.getCookie(source.getKey(),'sid')")
        #expect(cookie == "abc")
    }

    @Test func javaBase64EncodeSupportsUTF8RoundTrip() {
        let rule = AnalyzeRule()
        rule.setContent("ignored")
        let result = rule.getString("""
        @js:
        let raw = JSON.stringify({source:'番茄',tab:'小说'});
        let b64 = java.base64Encode(raw);
        java.hexDecodeToString('data:;base64,' + b64);
        """)
        #expect(result.contains("番茄"))
        #expect(result.contains("小说"))
    }

    // MARK: - HTML Unescape

    @Test func htmlUnescape() {
        let rule = AnalyzeRule()
        rule.setContent("<p>Tom &amp; Jerry &lt;3&gt;</p>")
        let result = rule.getString("p@text", unescape: true)
        #expect(result.contains("Tom & Jerry"))
    }

    // MARK: - Variable System

    @Test func putAndGet() {
        let rule = AnalyzeRule()
        var book = Book()
        book.bookUrl = "https://example.com/book/1"
        rule.ruleData = book
        rule.put("testKey", value: "testValue")
        let result = rule.get("testKey")
        #expect(result == "testValue")
    }

    @Test func getBookName() {
        let rule = AnalyzeRule()
        var book = Book()
        book.name = "Test Book"
        rule.ruleData = book
        let result = rule.get("bookName")
        #expect(result == "Test Book")
    }

    @Test func getChapterTitle() {
        let rule = AnalyzeRule()
        var chapter = BookChapter()
        chapter.title = "Chapter 1"
        rule.chapter = chapter
        let result = rule.get("title")
        #expect(result == "Chapter 1")
    }

    // MARK: - Empty/Nil Handling

    @Test func emptyRuleReturnsEmpty() {
        let rule = AnalyzeRule()
        rule.setContent(html)
        #expect(rule.getString(nil) == "")
        #expect(rule.getString("") == "")
        #expect(rule.getStringList(nil) == nil)
        #expect(rule.getElements("").isEmpty)
    }
}

@Suite("URL Resolution Tests")
struct URLResolutionTests {

    @Test func absoluteUrlPassthrough() {
        let result = resolveURL("https://example.com/page", base: "https://other.com")
        #expect(result == "https://example.com/page")
    }

    @Test func relativeUrl() {
        let result = resolveURL("/book/1", base: "https://example.com/search")
        #expect(result == "https://example.com/book/1")
    }

    @Test func emptyUrl() {
        let result = resolveURL("", base: "https://example.com")
        #expect(result == "")
    }

    @Test func dataUrl() {
        let result = resolveURL("data:text/html,hello", base: "https://example.com")
        #expect(result.hasPrefix("data:"))
    }
}

@Suite("HTML Unescape Tests")
struct HTMLUnescapeTests {

    @Test func basicEntities() {
        #expect("&amp;".htmlUnescape() == "&")
        #expect("&lt;".htmlUnescape() == "<")
        #expect("&gt;".htmlUnescape() == ">")
        #expect("&quot;".htmlUnescape() == "\"")
        #expect("&#39;".htmlUnescape() == "'")
        #expect("&nbsp;".htmlUnescape() == " ")
    }

    @Test func numericEntities() {
        #expect("&#65;".htmlUnescape() == "A")
        #expect("&#x41;".htmlUnescape() == "A")
    }

    @Test func mixedContent() {
        let input = "Tom &amp; Jerry &lt;3&gt;"
        let result = input.htmlUnescape()
        #expect(result == "Tom & Jerry <3>")
    }

    @Test func noEntities() {
        #expect("hello world".htmlUnescape() == "hello world")
    }
}

private actor CaptureHTTPClient: HTTPClientProtocol {
    struct Snapshot {
        var method: String = ""
        var url: String = ""
        var body: String? = nil
        var headers: [String: String] = [:]
    }

    private var snapshotValue = Snapshot()
    private var responseHeaders: [String: String] = [:]

    func get(url: String, headers: [String : String]) async throws -> StrResponse {
        snapshotValue = Snapshot(method: "GET", url: url, body: nil, headers: headers)
        return StrResponse(url: url, body: "ok", headers: responseHeaders)
    }

    func post(url: String, headers: [String : String], body: String?, contentType: String?) async throws -> StrResponse {
        snapshotValue = Snapshot(method: "POST", url: url, body: body, headers: headers)
        return StrResponse(url: url, body: "ok", headers: responseHeaders)
    }

    func head(url: String, headers: [String : String]) async throws -> StrResponse {
        snapshotValue = Snapshot(method: "HEAD", url: url, body: nil, headers: headers)
        return StrResponse(url: url, body: "", headers: responseHeaders)
    }

    func snapshot() -> Snapshot {
        snapshotValue
    }

    func setResponseHeaders(_ headers: [String: String]) {
        responseHeaders = headers
    }
}
