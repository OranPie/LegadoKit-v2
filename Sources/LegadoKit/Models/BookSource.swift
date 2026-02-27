import Foundation

public struct BookSource: Sendable {
    // Identity
    public var bookSourceUrl: String = ""
    public var bookSourceName: String = ""
    public var bookSourceGroup: String? = nil
    public var bookSourceType: Int = 0
    public var bookSourceComment: String? = nil
    public var variableComment: String? = nil
    // State
    public var customOrder: Int = 0
    public var enabled: Bool = true
    public var enabledExplore: Bool = true
    public var lastUpdateTime: Int64 = 0
    public var respondTime: Int64 = 180000
    public var weight: Int = 0
    // Network
    public var concurrentRate: String? = nil
    public var header: String? = nil
    public var loginUrl: String? = nil
    public var loginUi: String? = nil
    public var loginCheckJs: String? = nil
    public var coverDecodeJs: String? = nil
    public var enabledCookieJar: Bool? = true
    public var jsLib: String? = nil
    public var customButton: Bool? = nil
    public var eventListener: Bool? = nil
    public var sourceActions: String? = nil
    // URLs
    public var bookUrlPattern: String? = nil
    public var exploreUrl: String? = nil
    public var exploreScreen: String? = nil
    public var searchUrl: String? = nil
    // Rules
    public var ruleSearch: SearchRule? = nil
    public var ruleExplore: ExploreRule? = nil
    public var ruleBookInfo: BookInfoRule? = nil
    public var ruleToc: TocRule? = nil
    public var ruleContent: ContentRule? = nil
    public var ruleReview: ReviewRule? = nil

    public init() {}
}

extension BookSource: BaseSourceProtocol {
    public func getTag() -> String { bookSourceName }
    public func getKey() -> String { bookSourceUrl }
}

// MARK: - Codable

extension BookSource: Codable {
    enum CodingKeys: String, CodingKey {
        case bookSourceUrl, bookSourceName, bookSourceGroup, bookSourceType
        case bookSourceComment, variableComment, customOrder, enabled
        case enabledExplore, lastUpdateTime, respondTime, weight
        case concurrentRate, header, loginUrl, loginUi, loginCheckJs
        case coverDecodeJs, enabledCookieJar, jsLib, customButton, eventListener, sourceActions
        case bookUrlPattern, exploreUrl, exploreScreen, searchUrl
        case ruleSearch, ruleExplore, ruleBookInfo, ruleToc, ruleContent, ruleReview
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bookSourceUrl     = (try? c.decode(String.self, forKey: .bookSourceUrl)) ?? ""
        bookSourceName    = (try? c.decode(String.self, forKey: .bookSourceName)) ?? ""
        bookSourceGroup   = try? c.decode(String.self, forKey: .bookSourceGroup)
        bookSourceType    = (try? c.decode(Int.self, forKey: .bookSourceType)) ?? 0
        bookSourceComment = try? c.decode(String.self, forKey: .bookSourceComment)
        variableComment   = try? c.decode(String.self, forKey: .variableComment)
        customOrder       = (try? c.decode(Int.self, forKey: .customOrder)) ?? 0
        enabled           = (try? c.decode(Bool.self, forKey: .enabled)) ?? true
        enabledExplore    = (try? c.decode(Bool.self, forKey: .enabledExplore)) ?? true
        lastUpdateTime    = (try? c.decode(Int64.self, forKey: .lastUpdateTime)) ?? 0
        respondTime       = (try? c.decode(Int64.self, forKey: .respondTime)) ?? 180000
        weight            = (try? c.decode(Int.self, forKey: .weight)) ?? 0
        concurrentRate    = try? c.decode(String.self, forKey: .concurrentRate)
        header            = try? c.decode(String.self, forKey: .header)
        loginUrl          = try? c.decode(String.self, forKey: .loginUrl)
        loginUi           = try? c.decode(String.self, forKey: .loginUi)
        loginCheckJs      = try? c.decode(String.self, forKey: .loginCheckJs)
        coverDecodeJs     = try? c.decode(String.self, forKey: .coverDecodeJs)
        enabledCookieJar  = try? c.decode(Bool.self, forKey: .enabledCookieJar)
        jsLib             = try? c.decode(String.self, forKey: .jsLib)
        customButton      = try? c.decode(Bool.self, forKey: .customButton)
        eventListener     = try? c.decode(Bool.self, forKey: .eventListener)
        sourceActions     = try? c.decode(String.self, forKey: .sourceActions)
        bookUrlPattern    = try? c.decode(String.self, forKey: .bookUrlPattern)
        exploreUrl        = try? c.decode(String.self, forKey: .exploreUrl)
        exploreScreen     = try? c.decode(String.self, forKey: .exploreScreen)
        searchUrl         = try? c.decode(String.self, forKey: .searchUrl)
        ruleSearch        = decodeRule(SearchRule.self, from: c, forKey: .ruleSearch)
        ruleExplore       = decodeRule(ExploreRule.self, from: c, forKey: .ruleExplore)
        ruleBookInfo      = decodeRule(BookInfoRule.self, from: c, forKey: .ruleBookInfo)
        ruleToc           = decodeRule(TocRule.self, from: c, forKey: .ruleToc)
        ruleContent       = decodeRule(ContentRule.self, from: c, forKey: .ruleContent)
        ruleReview        = decodeRule(ReviewRule.self, from: c, forKey: .ruleReview)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(bookSourceUrl, forKey: .bookSourceUrl)
        try c.encode(bookSourceName, forKey: .bookSourceName)
        try c.encodeIfPresent(bookSourceGroup, forKey: .bookSourceGroup)
        try c.encode(bookSourceType, forKey: .bookSourceType)
        try c.encodeIfPresent(bookSourceComment, forKey: .bookSourceComment)
        try c.encodeIfPresent(variableComment, forKey: .variableComment)
        try c.encode(customOrder, forKey: .customOrder)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(enabledExplore, forKey: .enabledExplore)
        try c.encode(lastUpdateTime, forKey: .lastUpdateTime)
        try c.encode(respondTime, forKey: .respondTime)
        try c.encode(weight, forKey: .weight)
        try c.encodeIfPresent(concurrentRate, forKey: .concurrentRate)
        try c.encodeIfPresent(header, forKey: .header)
        try c.encodeIfPresent(loginUrl, forKey: .loginUrl)
        try c.encodeIfPresent(loginUi, forKey: .loginUi)
        try c.encodeIfPresent(loginCheckJs, forKey: .loginCheckJs)
        try c.encodeIfPresent(coverDecodeJs, forKey: .coverDecodeJs)
        try c.encodeIfPresent(enabledCookieJar, forKey: .enabledCookieJar)
        try c.encodeIfPresent(jsLib, forKey: .jsLib)
        try c.encodeIfPresent(customButton, forKey: .customButton)
        try c.encodeIfPresent(eventListener, forKey: .eventListener)
        try c.encodeIfPresent(sourceActions, forKey: .sourceActions)
        try c.encodeIfPresent(bookUrlPattern, forKey: .bookUrlPattern)
        try c.encodeIfPresent(exploreUrl, forKey: .exploreUrl)
        try c.encodeIfPresent(exploreScreen, forKey: .exploreScreen)
        try c.encodeIfPresent(searchUrl, forKey: .searchUrl)
        try c.encodeIfPresent(ruleSearch, forKey: .ruleSearch)
        try c.encodeIfPresent(ruleExplore, forKey: .ruleExplore)
        try c.encodeIfPresent(ruleBookInfo, forKey: .ruleBookInfo)
        try c.encodeIfPresent(ruleToc, forKey: .ruleToc)
        try c.encodeIfPresent(ruleContent, forKey: .ruleContent)
        try c.encodeIfPresent(ruleReview, forKey: .ruleReview)
    }
}

// Decode a rule field that may be a JSON object or a JSON-encoded string
private func decodeRule<T: Decodable, K: CodingKey>(_ type: T.Type,
                                                      from c: KeyedDecodingContainer<K>,
                                                      forKey key: K) -> T? {
    if let obj = try? c.decode(T.self, forKey: key) { return obj }
    if let str = try? c.decode(String.self, forKey: key),
       let data = str.data(using: .utf8) {
        return try? JSONDecoder().decode(T.self, from: data)
    }
    return nil
}
