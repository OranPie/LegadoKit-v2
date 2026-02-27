import Testing
import Foundation
@testable import LegadoKit

@Suite("AnalyzeByCSS Tests")
struct AnalyzeByCSSTests {

    let html = """
    <html><body>
    <div class="book-list">
        <div class="item">
            <h3 class="title">Book One</h3>
            <span class="author">Author A</span>
            <a href="/book/1">Link</a>
            <img src="/cover/1.jpg">
            <p class="intro">First book intro</p>
        </div>
        <div class="item">
            <h3 class="title">Book Two</h3>
            <span class="author">Author B</span>
            <a href="/book/2">Link</a>
            <img src="/cover/2.jpg">
            <p class="intro">Second book intro</p>
        </div>
        <div class="item">
            <h3 class="title">Book Three</h3>
            <span class="author">Author C</span>
            <a href="/book/3">Link</a>
        </div>
    </div>
    </body></html>
    """

    @Test func getStringText() throws {
        let analyzer = try AnalyzeByCSS(html)
        let result = analyzer.getString("h3.title@text")
        #expect(result.contains("Book One"))
        #expect(result.contains("Book Two"))
    }

    @Test func getStringAttr() throws {
        let analyzer = try AnalyzeByCSS(html)
        let result = analyzer.getString("a@href")
        #expect(result.contains("/book/1"))
    }

    @Test func getStringHtml() throws {
        let analyzer = try AnalyzeByCSS(html)
        let result = analyzer.getString("p.intro@html")
        #expect(result.contains("First book intro"))
    }

    @Test func getStringList() throws {
        let analyzer = try AnalyzeByCSS(html)
        let list = analyzer.getStringList("h3.title@text")
        #expect(list.count == 3)
        #expect(list[0] == "Book One")
        #expect(list[1] == "Book Two")
        #expect(list[2] == "Book Three")
    }

    @Test func getElements() throws {
        let analyzer = try AnalyzeByCSS(html)
        let elements = analyzer.getElements("div.item")
        #expect(elements.count == 3)
    }

    @Test func getElementsWithIndex() throws {
        let analyzer = try AnalyzeByCSS(html)
        let elements = analyzer.getElements("div.item!0")
        #expect(elements.count == 2)
        let text = try elements[0].select("h3.title").first()?.text()
        #expect(text == "Book Two")
    }

    @Test func getElementsNegativeIndex() throws {
        let analyzer = try AnalyzeByCSS(html)
        let elements = analyzer.getElements("div.item!-1")
        #expect(elements.count == 2)
        let text = try elements[1].select("h3.title").first()?.text()
        #expect(text == "Book Two")
    }

    @Test func getString0() throws {
        let analyzer = try AnalyzeByCSS(html)
        let result = analyzer.getString0("h3.title@text")
        #expect(result == "Book One")
    }

    @Test func imgSrc() throws {
        let analyzer = try AnalyzeByCSS(html)
        let list = analyzer.getStringList("img@src")
        #expect(list.count == 2)
        #expect(list[0] == "/cover/1.jpg")
    }

    @Test func dotIndexFirst() throws {
        let analyzer = try AnalyzeByCSS(html)
        let elements = analyzer.getElements("div.item.0")
        #expect(elements.count == 1)
        let text = try elements[0].select("h3.title").first()?.text()
        #expect(text == "Book One")
    }

    @Test func dotIndexLast() throws {
        let analyzer = try AnalyzeByCSS(html)
        let elements = analyzer.getElements("div.item.-1")
        #expect(elements.count == 1)
        let text = try elements[0].select("h3.title").first()?.text()
        #expect(text == "Book Three")
    }

    @Test func bangExcludeIndex() throws {
        let analyzer = try AnalyzeByCSS(html)
        let elements = analyzer.getElements("div.item!0")
        #expect(elements.count == 2)
    }

    @Test func bracketSingleIndex() throws {
        let analyzer = try AnalyzeByCSS(html)
        let elements = analyzer.getElements("div.item[1]")
        #expect(elements.count == 1)
        let text = try elements[0].select("h3.title").first()?.text()
        #expect(text == "Book Two")
    }

    @Test func bracketNegativeIndex() throws {
        let analyzer = try AnalyzeByCSS(html)
        let elements = analyzer.getElements("div.item[-1]")
        #expect(elements.count == 1)
        let text = try elements[0].select("h3.title").first()?.text()
        #expect(text == "Book Three")
    }

    @Test func bracketRange() throws {
        let analyzer = try AnalyzeByCSS(html)
        let elements = analyzer.getElements("div.item[0:1]")
        #expect(elements.count == 2)
        let first = try elements[0].select("h3.title").first()?.text()
        let second = try elements[1].select("h3.title").first()?.text()
        #expect(first == "Book One")
        #expect(second == "Book Two")
    }

    @Test func bracketMultipleIndexes() throws {
        let analyzer = try AnalyzeByCSS(html)
        let elements = analyzer.getElements("div.item[0,2]")
        #expect(elements.count == 2)
        let first = try elements[0].select("h3.title").first()?.text()
        let second = try elements[1].select("h3.title").first()?.text()
        #expect(first == "Book One")
        #expect(second == "Book Three")
    }

    @Test func bracketRangeStep() throws {
        let analyzer = try AnalyzeByCSS(html)
        let elements = analyzer.getElements("div.item[0:2:2]")
        #expect(elements.count == 2)
        let first = try elements[0].select("h3.title").first()?.text()
        let second = try elements[1].select("h3.title").first()?.text()
        #expect(first == "Book One")
        #expect(second == "Book Three")
    }

    @Test func bracketExcludeIndex() throws {
        let analyzer = try AnalyzeByCSS(html)
        let elements = analyzer.getElements("div.item[!1]")
        #expect(elements.count == 2)
        let first = try elements[0].select("h3.title").first()?.text()
        let second = try elements[1].select("h3.title").first()?.text()
        #expect(first == "Book One")
        #expect(second == "Book Three")
    }

    @Test func bracketReverseRange() throws {
        let analyzer = try AnalyzeByCSS(html)
        let elements = analyzer.getElements("div.item[-1:0]")
        #expect(elements.count == 3)
        let first = try elements[0].select("h3.title").first()?.text()
        let last = try elements[2].select("h3.title").first()?.text()
        #expect(first == "Book Three")
        #expect(last == "Book One")
    }

    @Test func tagShortSelector() throws {
        let analyzer = try AnalyzeByCSS(html)
        let elements = analyzer.getElements("tag.div.0")
        #expect(elements.count == 1)
    }

    @Test func classShortSelector() throws {
        let analyzer = try AnalyzeByCSS(html)
        let elements = analyzer.getElements("class.item.0")
        #expect(elements.count == 1)
    }

    @Test func chainedSelectorsGetStringList() throws {
        let analyzer = try AnalyzeByCSS(html)
        let list = analyzer.getStringList("div.item@h3.title@text")
        #expect(list.count == 3)
        #expect(list[0] == "Book One")
        #expect(list[2] == "Book Three")
    }

    @Test func chainedSelectorsGetElements() throws {
        let analyzer = try AnalyzeByCSS(html)
        let elements = analyzer.getElements("div.item@a")
        #expect(elements.count == 3)
        let href = try elements[0].attr("href")
        #expect(href == "/book/1")
    }

    @Test func cssModeRule() throws {
        let analyzer = try AnalyzeByCSS(html)
        let list = analyzer.getStringList("@CSS:div.item h3.title@text")
        #expect(list.count == 3)
        #expect(list[1] == "Book Two")
    }

    @Test func orOperator() throws {
        let analyzer = try AnalyzeByCSS(html)
        let list = analyzer.getStringList("span.nonexistent@text||h3.title@text")
        #expect(list.count == 3)
        #expect(list[0] == "Book One")
    }

    @Test func andOperator() throws {
        let analyzer = try AnalyzeByCSS(html)
        let result = analyzer.getString("h3.title@text&&span.author@text")
        #expect(result.contains("Book One"))
        #expect(result.contains("Author A"))
    }
}

@Suite("AnalyzeByJSONPath Tests")
struct AnalyzeByJSONPathTests {

    let json = """
    {
        "data": {
            "books": [
                {"name": "Book One", "author": "Author A", "url": "/book/1"},
                {"name": "Book Two", "author": "Author B", "url": "/book/2"},
                {"name": "Book Three", "author": "Author C", "url": "/book/3"}
            ],
            "total": 3
        }
    }
    """

    @Test func getString() throws {
        let analyzer = try AnalyzeByJSONPath(json)
        let result = analyzer.getString("$.data.total")
        #expect(result == "3")
    }

    @Test func getStringList() throws {
        let analyzer = try AnalyzeByJSONPath(json)
        let list = analyzer.getStringList("$.data.books[*].name")
        #expect(list.count == 3)
        #expect(list[0] == "Book One")
        #expect(list[2] == "Book Three")
    }

    @Test func getList() throws {
        let analyzer = try AnalyzeByJSONPath(json)
        let list = analyzer.getList("$.data.books[*]")
        #expect(list.count == 3)
    }

    @Test func getObject() throws {
        let analyzer = try AnalyzeByJSONPath(json)
        let obj = analyzer.getObject("$.data.books[0]")
        #expect(obj != nil)
    }

    @Test func orOperator() throws {
        let analyzer = try AnalyzeByJSONPath(json)
        let list = analyzer.getStringList("$.nonexistent||$.data.books[*].name")
        #expect(list.count == 3)
    }
}

@Suite("AnalyzeByRegex Tests")
struct AnalyzeByRegexTests {

    @Test func getString() {
        let content = "Chapter 123: The Beginning"
        let result = AnalyzeByRegex.getString(content, rule: "Chapter (\\d+)")
        #expect(result == "123")
    }

    @Test func getStringNoMatch() {
        let result = AnalyzeByRegex.getString("hello", rule: "\\d+")
        #expect(result == nil)
    }

    @Test func getStringList() {
        let content = "a1 b2 c3 d4"
        let list = AnalyzeByRegex.getStringList(content, rule: "([a-z])\\d")
        #expect(list.count == 4)
        #expect(list[0] == "a")
    }

    @Test func replace() {
        let result = AnalyzeByRegex.replace("hello world", pattern: "world", replacement: "swift")
        #expect(result == "hello swift")
    }

    @Test func replaceFirst() {
        let result = AnalyzeByRegex.replace("aaa", pattern: "a", replacement: "b", replaceFirst: true)
        #expect(result == "b")
    }

    @Test func replaceFirstNoMatch() {
        let result = AnalyzeByRegex.replace("aaa", pattern: "x", replacement: "b", replaceFirst: true)
        #expect(result == "")
    }

    @Test func replaceAll() {
        let result = AnalyzeByRegex.replace("aaa", pattern: "a", replacement: "b")
        #expect(result == "bbb")
    }
}
