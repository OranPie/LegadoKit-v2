import Testing
import Foundation
@testable import LegadoKit

@Suite("BookSource Codable Tests")
struct BookSourceCodableTests {

    func loadFixture(_ name: String) throws -> Data {
        let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures")!
        return try Data(contentsOf: url)
    }

    @Test func decodeBookSourceArray() throws {
        let data = try loadFixture("sample_sources.json")
        let sources = try JSONDecoder().decode([BookSource].self, from: data)
        #expect(sources.count == 2)

        let s1 = sources[0]
        #expect(s1.bookSourceUrl == "https://example.com/source1")
        #expect(s1.bookSourceName == "测试书源")
        #expect(s1.bookSourceGroup == "测试")
        #expect(s1.bookSourceType == 0)
        #expect(s1.enabled == true)
        #expect(s1.customOrder == 1)
        #expect(s1.weight == 10)
        #expect(s1.concurrentRate == "1/1000")
        #expect(s1.searchUrl?.contains("{{key}}") == true)
    }

    @Test func decodeSearchRuleAsObject() throws {
        let data = try loadFixture("sample_sources.json")
        let sources = try JSONDecoder().decode([BookSource].self, from: data)
        let rule = sources[0].ruleSearch
        #expect(rule != nil)
        #expect(rule?.bookList == "div.book-list > div.item")
        #expect(rule?.name == "h3.title@text")
        #expect(rule?.author == "span.author@text")
        #expect(rule?.coverUrl == "img@src")
    }

    @Test func decodeSearchRuleAsString() throws {
        let data = try loadFixture("sample_sources.json")
        let sources = try JSONDecoder().decode([BookSource].self, from: data)
        let rule = sources[1].ruleSearch
        #expect(rule != nil)
        #expect(rule?.bookList == "$.data[*]")
        #expect(rule?.name == "$.name")
        #expect(rule?.author == "$.author")
        #expect(rule?.bookUrl == "$.url")
    }

    @Test func decodeTocRule() throws {
        let data = try loadFixture("sample_sources.json")
        let sources = try JSONDecoder().decode([BookSource].self, from: data)
        let toc = sources[0].ruleToc
        #expect(toc != nil)
        #expect(toc?.chapterList == "ul.chapter-list > li")
        #expect(toc?.chapterName == "a@text")
        #expect(toc?.chapterUrl == "a@href")
        #expect(toc?.nextTocUrl == "a.next-page@href")
    }

    @Test func decodeContentRule() throws {
        let data = try loadFixture("sample_sources.json")
        let sources = try JSONDecoder().decode([BookSource].self, from: data)
        let content = sources[0].ruleContent
        #expect(content != nil)
        #expect(content?.content == "div.content@html")
        #expect(content?.replaceRegex == "广告##")
    }

    @Test func decodeBookInfoRule() throws {
        let data = try loadFixture("sample_sources.json")
        let sources = try JSONDecoder().decode([BookSource].self, from: data)
        let info = sources[0].ruleBookInfo
        #expect(info != nil)
        #expect(info?.name == "h1.book-name@text")
        #expect(info?.tocUrl == "a.toc-link@href")
        #expect(info?.coverUrl == "img.cover@src")
    }

    @Test func roundTripEncodeDecode() throws {
        let data = try loadFixture("sample_sources.json")
        let sources = try JSONDecoder().decode([BookSource].self, from: data)
        let reEncoded = try JSONEncoder().encode(sources)
        let decoded2 = try JSONDecoder().decode([BookSource].self, from: reEncoded)
        #expect(decoded2.count == sources.count)
        #expect(decoded2[0].bookSourceUrl == sources[0].bookSourceUrl)
        #expect(decoded2[0].bookSourceName == sources[0].bookSourceName)
        #expect(decoded2[0].ruleSearch?.bookList == sources[0].ruleSearch?.bookList)
        #expect(decoded2[1].ruleSearch?.bookList == sources[1].ruleSearch?.bookList)
    }

    @Test func headerMapParsing() throws {
        let data = try loadFixture("sample_sources.json")
        let sources = try JSONDecoder().decode([BookSource].self, from: data)
        let headers = sources[0].getHeaderMap()
        #expect(headers["User-Agent"] == "Mozilla/5.0")
    }

    @Test func sourceActionsRoundTrip() throws {
        var source = BookSource()
        source.bookSourceUrl = "https://source-actions.example"
        source.bookSourceName = "Source Actions"
        source.sourceActions = "[{\"name\":\"Refresh\",\"type\":\"button\",\"action\":\"run()\"}]"
        let data = try JSONEncoder().encode(source)
        let decoded = try JSONDecoder().decode(BookSource.self, from: data)
        #expect(decoded.sourceActions?.contains("Refresh") == true)
    }
}

@Suite("RssSource Codable Tests")
struct RssSourceCodableTests {

    func loadFixture(_ name: String) throws -> Data {
        let url = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures")!
        return try Data(contentsOf: url)
    }

    @Test func decodeRssSource() throws {
        let data = try loadFixture("sample_rss_source.json")
        let source = try JSONDecoder().decode(RssSource.self, from: data)
        #expect(source.sourceUrl == "https://example.com/rss")
        #expect(source.sourceName == "测试RSS源")
        #expect(source.sourceGroup == "新闻")
        #expect(source.ruleArticles == "div.article-list > div.item")
        #expect(source.ruleTitle == "h2@text")
        #expect(source.ruleContent == "div.content@html")
        #expect(source.enableJs == true)
    }

    @Test func roundTripRssSource() throws {
        let data = try loadFixture("sample_rss_source.json")
        let source = try JSONDecoder().decode(RssSource.self, from: data)
        let reEncoded = try JSONEncoder().encode(source)
        let decoded2 = try JSONDecoder().decode(RssSource.self, from: reEncoded)
        #expect(decoded2.sourceUrl == source.sourceUrl)
        #expect(decoded2.sourceName == source.sourceName)
        #expect(decoded2.ruleArticles == source.ruleArticles)
        #expect(decoded2.ruleContent == source.ruleContent)
    }
}

@Suite("Model Codable Tests")
struct ModelCodableTests {

    @Test func bookRoundTrip() throws {
        var book = Book()
        book.bookUrl = "https://example.com/book/1"
        book.name = "测试书籍"
        book.author = "作者"
        book.kind = "玄幻,修仙"
        book.totalChapterNum = 100
        let data = try JSONEncoder().encode(book)
        let decoded = try JSONDecoder().decode(Book.self, from: data)
        #expect(decoded.bookUrl == book.bookUrl)
        #expect(decoded.name == book.name)
        #expect(decoded.author == book.author)
        #expect(decoded.kind == book.kind)
        #expect(decoded.totalChapterNum == 100)
    }

    @Test func bookChapterRoundTrip() throws {
        var ch = BookChapter()
        ch.url = "https://example.com/chapter/1"
        ch.title = "第一章"
        ch.bookUrl = "https://example.com/book/1"
        ch.index = 0
        ch.isVip = true
        let data = try JSONEncoder().encode(ch)
        let decoded = try JSONDecoder().decode(BookChapter.self, from: data)
        #expect(decoded.url == ch.url)
        #expect(decoded.title == ch.title)
        #expect(decoded.isVip == true)
        #expect(decoded.index == 0)
    }

    @Test func searchBookRoundTrip() throws {
        var sb = SearchBook()
        sb.bookUrl = "https://example.com/book/1"
        sb.name = "测试"
        sb.author = "作者"
        sb.origin = "https://example.com/source1"
        let data = try JSONEncoder().encode(sb)
        let decoded = try JSONDecoder().decode(SearchBook.self, from: data)
        #expect(decoded.bookUrl == sb.bookUrl)
        #expect(decoded.name == sb.name)
    }

    @Test func rssArticleRoundTrip() throws {
        var article = RssArticle()
        article.origin = "https://example.com/rss"
        article.title = "测试文章"
        article.link = "https://example.com/article/1"
        article.pubDate = "2024-01-01"
        let data = try JSONEncoder().encode(article)
        let decoded = try JSONDecoder().decode(RssArticle.self, from: data)
        #expect(decoded.origin == article.origin)
        #expect(decoded.title == article.title)
        #expect(decoded.link == article.link)
    }

    @Test func ruleDataProtocol() throws {
        var book = Book()
        book.putVariable(key: "test", value: "hello")
        #expect(book.getVariable(key: "test") == "hello")
        book.putVariable(key: "test", value: nil)
        #expect(book.getVariable(key: "test") == nil)
    }
}
