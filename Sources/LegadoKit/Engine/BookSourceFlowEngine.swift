import Foundation

/// High-level source flow facade for search/detail/toc/chapter operations.
public actor BookSourceFlowEngine {
    private let webBook: WebBookEngine

    public init(httpClient: HTTPClientProtocol = URLSessionHTTPClient.shared) {
        self.webBook = WebBookEngine(httpClient: httpClient)
    }

    public func search(source: BookSource, keyword: String, page: Int = 1) async throws -> [SearchBook] {
        try await webBook.searchBooks(source: source, keyword: keyword, page: page)
    }

    public func detail(source: BookSource, bookUrl: String) async throws -> Book {
        var book = Book()
        book.origin = source.bookSourceUrl
        book.originName = source.bookSourceName
        book.type = source.bookSourceType
        book.bookUrl = bookUrl
        try await webBook.getBookInfo(source: source, book: &book)
        return book
    }

    public func toc(source: BookSource, bookUrl: String, tocUrlOverride: String? = nil) async throws -> [BookChapter] {
        var book = Book()
        book.origin = source.bookSourceUrl
        book.originName = source.bookSourceName
        book.type = source.bookSourceType
        book.bookUrl = bookUrl
        book.tocUrl = tocUrlOverride ?? bookUrl
        return try await webBook.getChapterList(source: source, book: book)
    }

    public func chapters(source: BookSource, bookUrl: String, tocUrlOverride: String? = nil) async throws -> [BookChapter] {
        try await toc(source: source, bookUrl: bookUrl, tocUrlOverride: tocUrlOverride)
    }
}
