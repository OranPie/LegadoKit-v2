import Foundation

public struct SearchRule: Codable, Sendable {
    public var checkKeyWord: String? = nil
    public var bookList: String? = nil
    public var name: String? = nil
    public var author: String? = nil
    public var intro: String? = nil
    public var kind: String? = nil
    public var lastChapter: String? = nil
    public var updateTime: String? = nil
    public var bookUrl: String? = nil
    public var coverUrl: String? = nil
    public var wordCount: String? = nil
    public init() {}
}

public struct ExploreRule: Codable, Sendable {
    public var bookList: String? = nil
    public var name: String? = nil
    public var author: String? = nil
    public var intro: String? = nil
    public var kind: String? = nil
    public var lastChapter: String? = nil
    public var updateTime: String? = nil
    public var bookUrl: String? = nil
    public var coverUrl: String? = nil
    public var wordCount: String? = nil
    public init() {}
}

public struct BookInfoRule: Codable, Sendable {
    public var `init`: String? = nil
    public var name: String? = nil
    public var author: String? = nil
    public var intro: String? = nil
    public var kind: String? = nil
    public var lastChapter: String? = nil
    public var updateTime: String? = nil
    public var coverUrl: String? = nil
    public var tocUrl: String? = nil
    public var wordCount: String? = nil
    public var canReName: String? = nil
    public var downloadUrls: String? = nil
    public init() {}
}

public struct TocRule: Codable, Sendable {
    public var preUpdateJs: String? = nil
    public var chapterList: String? = nil
    public var chapterName: String? = nil
    public var chapterUrl: String? = nil
    public var formatJs: String? = nil
    public var isVolume: String? = nil
    public var isVip: String? = nil
    public var isPay: String? = nil
    public var updateTime: String? = nil
    public var nextTocUrl: String? = nil
    public init() {}
}

public struct ContentRule: Codable, Sendable {
    public var content: String? = nil
    public var title: String? = nil
    public var nextContentUrl: String? = nil
    public var webJs: String? = nil
    public var sourceRegex: String? = nil
    public var replaceRegex: String? = nil
    public var imageStyle: String? = nil
    public var imageDecode: String? = nil
    public var payAction: String? = nil
    public init() {}
}

public struct ExploreKind: Codable, Sendable {
    public var title: String = ""
    public var url: String? = nil
    public init() {}
    public init(title: String, url: String?) {
        self.title = title
        self.url = url
    }
}

public struct ReviewRule: Codable, Sendable {
    public var reviewUrl: String? = nil
    public var avatarRule: String? = nil
    public var contentRule: String? = nil
    public var postTimeRule: String? = nil
    public var reviewQuoteUrl: String? = nil
    public var voteUpUrl: String? = nil
    public var voteDownUrl: String? = nil
    public var postReviewUrl: String? = nil
    public var postQuoteUrl: String? = nil
    public var deleteUrl: String? = nil
    public init() {}
}
