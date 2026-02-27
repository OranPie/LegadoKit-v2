import Foundation

/// Port of Legado's WebBook — orchestrates search, book info, TOC, and content fetching.
public actor WebBookEngine {
    private let httpClient: HTTPClientProtocol
    private let loginEngine = SourceLoginEngine()

    public init(httpClient: HTTPClientProtocol = URLSessionHTTPClient.shared) {
        self.httpClient = httpClient
    }

    // MARK: - Search

    public func searchBooks(source: BookSource, keyword: String, page: Int = 1) async throws -> [SearchBook] {
        do {
            await ensureLoginIfNeeded(source: source)
            setLastErrorCode("", sourceKey: source.getKey())
            guard let searchUrl = source.searchUrl, !searchUrl.isEmpty else { return [] }

            let analyzeUrl = AnalyzeUrl(
                ruleUrl: searchUrl,
                key: keyword,
                page: page,
                source: source
            )
            let response = try await analyzeUrl.getStrResponse(httpClient: httpClient)
            guard !response.body.isEmpty else { return [] }

            let analyzeRule = AnalyzeRule(source: source)
            analyzeRule.setContent(response.body, baseUrl: response.url)

            guard let ruleSearch = source.ruleSearch,
                  let bookListRule = ruleSearch.bookList, !bookListRule.isEmpty
            else { return [] }

            let elements = analyzeRule.getElements(bookListRule)
            var books: [SearchBook] = []

            for element in elements {
                analyzeRule.setContent(element)
                var book = SearchBook()
                book.origin = source.bookSourceUrl
                book.originName = source.bookSourceName
                book.type = source.bookSourceType
                book.originOrder = source.customOrder
                book.name = analyzeRule.getString(ruleSearch.name)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if book.name.isEmpty { continue }
                book.author = analyzeRule.getString(ruleSearch.author)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                book.bookUrl = analyzeRule.getString(ruleSearch.bookUrl, isUrl: true)
                if book.bookUrl.isEmpty { continue }
                book.coverUrl = analyzeRule.getString(ruleSearch.coverUrl, isUrl: true)
                book.intro = analyzeRule.getString(ruleSearch.intro)
                book.kind = analyzeRule.getString(ruleSearch.kind)
                book.latestChapterTitle = analyzeRule.getString(ruleSearch.lastChapter)
                book.wordCount = analyzeRule.getString(ruleSearch.wordCount)
                books.append(book)
            }
            return books
        } catch {
            setLastErrorCode(classify(error), sourceKey: source.getKey())
            throw error
        }
    }

    // MARK: - Book Info

    public func getBookInfo(source: BookSource, book: inout Book) async throws {
        do {
            await ensureLoginIfNeeded(source: source)
            setLastErrorCode("", sourceKey: source.getKey())
            let infoRule = source.ruleBookInfo

            let analyzeUrl = AnalyzeUrl(
                ruleUrl: book.bookUrl,
                source: source,
                ruleData: book
            )
            let response = try await analyzeUrl.getStrResponse(httpClient: httpClient)
            guard !response.body.isEmpty else {
                throw LegadoError.emptyContent(url: book.bookUrl)
            }

            let analyzeRule = AnalyzeRule(ruleData: book, source: source)
            analyzeRule.setContent(response.body, baseUrl: response.url)

            // Legado parity: init mutates analysis content, not request URL.
            if let initRule = infoRule?.`init`, !initRule.isEmpty,
               let initContent = analyzeRule.getElement(initRule) {
                analyzeRule.setContent(initContent)
            }

            guard let infoRule = infoRule else { return }

            let name = analyzeRule.getString(infoRule.name)
            if !name.isEmpty { book.name = name }
            let author = analyzeRule.getString(infoRule.author)
            if !author.isEmpty { book.author = author }
            let intro = analyzeRule.getString(infoRule.intro)
            if !intro.isEmpty { book.intro = intro }
            let kind = analyzeRule.getString(infoRule.kind)
            if !kind.isEmpty { book.kind = kind }
            let coverUrl = analyzeRule.getString(infoRule.coverUrl, isUrl: true)
            if !coverUrl.isEmpty { book.coverUrl = coverUrl }
            let lastChapter = analyzeRule.getString(infoRule.lastChapter)
            if !lastChapter.isEmpty { book.latestChapterTitle = lastChapter }
            let wordCount = analyzeRule.getString(infoRule.wordCount)
            if !wordCount.isEmpty { book.wordCount = wordCount }
            let tocUrl = analyzeRule.getString(infoRule.tocUrl, isUrl: true)
            if !tocUrl.isEmpty {
                book.tocUrl = tocUrl
            } else {
                book.tocUrl = book.bookUrl
            }
        } catch {
            setLastErrorCode(classify(error), sourceKey: source.getKey())
            throw error
        }
    }

    // MARK: - Chapter List

    public func getChapterList(source: BookSource, book: Book) async throws -> [BookChapter] {
        do {
            await ensureLoginIfNeeded(source: source)
            setLastErrorCode("", sourceKey: source.getKey())
            guard let tocRule = source.ruleToc,
                  let chapterListRule = tocRule.chapterList, !chapterListRule.isEmpty
            else { throw LegadoError.emptyToc(bookUrl: book.bookUrl) }

            var chapters: [BookChapter] = []
            var tocUrl = book.tocUrl.isEmpty ? book.bookUrl : book.tocUrl
            var pageCount = 0
            let maxPages = 1000

            while !tocUrl.isEmpty && pageCount < maxPages {
                pageCount += 1
                let analyzeUrl = AnalyzeUrl(
                    ruleUrl: tocUrl,
                    source: source,
                    ruleData: book
                )
                let response = try await analyzeUrl.getStrResponse(httpClient: httpClient)
                guard !response.body.isEmpty else { break }

                let analyzeRule = AnalyzeRule(ruleData: book, source: source)
                analyzeRule.setContent(response.body, baseUrl: response.url)

                let elements = analyzeRule.getElements(chapterListRule)
                for element in elements {
                    analyzeRule.setContent(element)
                    var chapter = BookChapter()
                    chapter.bookUrl = book.bookUrl
                    chapter.index = chapters.count
                    chapter.title = analyzeRule.getString(tocRule.chapterName)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    chapter.url = analyzeRule.getString(tocRule.chapterUrl, isUrl: true)
                    chapter.url = enrichChapterDataURLIfNeeded(chapter.url, element: element, title: chapter.title)
                    if chapter.url.isEmpty { chapter.url = tocUrl }
                    chapter.baseUrl = response.url

                    if let isVolumeRule = tocRule.isVolume, !isVolumeRule.isEmpty {
                        let v = analyzeRule.getString(isVolumeRule)
                        chapter.isVolume = !v.isEmpty && v != "false" && v != "0"
                    }
                    if let isVipRule = tocRule.isVip, !isVipRule.isEmpty {
                        let v = analyzeRule.getString(isVipRule)
                        chapter.isVip = !v.isEmpty && v != "false" && v != "0"
                    }
                    if let isPayRule = tocRule.isPay, !isPayRule.isEmpty {
                        let v = analyzeRule.getString(isPayRule)
                        chapter.isPay = !v.isEmpty && v != "false" && v != "0"
                    }

                    chapters.append(chapter)
                }

                // Pagination
                if let nextTocRule = tocRule.nextTocUrl, !nextTocRule.isEmpty {
                    let nextUrl = analyzeRule.getString(nextTocRule, isUrl: true)
                    if !nextUrl.isEmpty && nextUrl != tocUrl {
                        tocUrl = nextUrl
                    } else {
                        break
                    }
                } else {
                    break
                }
            }

            guard !chapters.isEmpty else {
                throw LegadoError.emptyToc(bookUrl: book.bookUrl)
            }
            return chapters
        } catch {
            setLastErrorCode(classify(error), sourceKey: source.getKey())
            throw error
        }
    }

    // MARK: - Content

    public func getContent(source: BookSource, book: Book, chapter: BookChapter) async throws -> String {
        do {
            await ensureLoginIfNeeded(source: source)
            setLastErrorCode("", sourceKey: source.getKey())
            guard let contentRule = source.ruleContent,
                  let contentRuleStr = contentRule.content, !contentRuleStr.isEmpty
            else { throw LegadoError.emptyContent(url: chapter.url) }

            var allContent = ""
            var contentUrl = chapter.url
            var pageCount = 0
            let maxPages = 1000

            while !contentUrl.isEmpty && pageCount < maxPages {
                pageCount += 1
                let analyzeUrl = AnalyzeUrl(
                    ruleUrl: contentUrl,
                    source: source,
                    ruleData: book
                )
                let response = try await analyzeUrl.getStrResponse(httpClient: httpClient)
                guard !response.body.isEmpty else { break }

                let analyzeRule = AnalyzeRule(ruleData: book, source: source)
                analyzeRule.chapter = chapter
                analyzeRule.setContent(response.body, baseUrl: response.url)

                let content = analyzeRule.getString(contentRuleStr)
                if !allContent.isEmpty && !content.isEmpty {
                    allContent += "\n"
                }
                allContent += content

                // Multi-page content
                if let nextRule = contentRule.nextContentUrl, !nextRule.isEmpty {
                    let nextUrl = analyzeRule.getString(nextRule, isUrl: true)
                    if !nextUrl.isEmpty && nextUrl != contentUrl {
                        contentUrl = nextUrl
                    } else {
                        break
                    }
                } else {
                    break
                }
            }

            // Apply replaceRegex
            if let replaceRegex = contentRule.replaceRegex, !replaceRegex.isEmpty {
                allContent = applyReplaceRules(allContent, rules: replaceRegex)
            }
            return allContent
        } catch {
            setLastErrorCode(classify(error), sourceKey: source.getKey())
            throw error
        }
    }

    // MARK: - Explore

    public func exploreBooks(source: BookSource, url: String, page: Int = 1) async throws -> [SearchBook] {
        do {
            await ensureLoginIfNeeded(source: source)
            setLastErrorCode("", sourceKey: source.getKey())
            let analyzeUrl = AnalyzeUrl(
                ruleUrl: url,
                page: page,
                source: source
            )
            let response = try await analyzeUrl.getStrResponse(httpClient: httpClient)
            guard !response.body.isEmpty else { return [] }

            let analyzeRule = AnalyzeRule(source: source)
            analyzeRule.setContent(response.body, baseUrl: response.url)

            let ruleExplore = source.ruleExplore
            guard let bookListRule = ruleExplore?.bookList, !bookListRule.isEmpty else { return [] }

            let elements = analyzeRule.getElements(bookListRule)
            var books: [SearchBook] = []

            for element in elements {
                analyzeRule.setContent(element)
                var book = SearchBook()
                book.origin = source.bookSourceUrl
                book.originName = source.bookSourceName
                book.type = source.bookSourceType
                book.name = analyzeRule.getString(ruleExplore?.name)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if book.name.isEmpty { continue }
                book.author = analyzeRule.getString(ruleExplore?.author)
                book.bookUrl = analyzeRule.getString(ruleExplore?.bookUrl, isUrl: true)
                if book.bookUrl.isEmpty { continue }
                book.coverUrl = analyzeRule.getString(ruleExplore?.coverUrl, isUrl: true)
                book.intro = analyzeRule.getString(ruleExplore?.intro)
                book.kind = analyzeRule.getString(ruleExplore?.kind)
                book.latestChapterTitle = analyzeRule.getString(ruleExplore?.lastChapter)
                book.wordCount = analyzeRule.getString(ruleExplore?.wordCount)
                books.append(book)
            }
            return books
        } catch {
            setLastErrorCode(classify(error), sourceKey: source.getKey())
            throw error
        }
    }

    // MARK: - Helpers

    private func applyReplaceRules(_ content: String, rules: String) -> String {
        var result = content
        // replaceRegex format: "pattern##replacement" per line
        let lines = rules.components(separatedBy: "\n")
        for line in lines {
            let parts = line.components(separatedBy: "##")
            guard !parts.isEmpty, !parts[0].isEmpty else { continue }
            let pattern = parts[0]
            let replacement = parts.count > 1 ? parts[1] : ""
            result = AnalyzeByRegex.replace(result, pattern: pattern, replacement: replacement)
        }
        return result
    }

    private func ensureLoginIfNeeded(source: BookSource) async {
        guard let loginUrl = source.loginUrl?.trimmingCharacters(in: .whitespacesAndNewlines),
              !loginUrl.isEmpty
        else { return }

        let loginInfoMap = SourceRuntimeAPI.getLoginInfoMap(sourceKey: source.getKey())
        guard !loginInfoMap.isEmpty else { return }
        SourceRuntimeStateStore.shared.mutate(sourceKey: source.getKey()) { state in
            state.autoLoginAttempted = true
            state.autoLoginSucceeded = nil
        }
        let result = await loginEngine.executeLogin(source: source, formData: loginInfoMap)
        SourceRuntimeStateStore.shared.mutate(sourceKey: source.getKey()) { state in
            state.autoLoginAttempted = true
            state.autoLoginSucceeded = result.success
            state.lastErrorCode = result.success ? "" : "auto_login_failed"
        }
    }

    private func setLastErrorCode(_ code: String, sourceKey: String) {
        SourceRuntimeStateStore.shared.mutate(sourceKey: sourceKey) { state in
            state.lastErrorCode = code
        }
    }

    private func classify(_ error: Error) -> String {
        guard let legadoError = error as? LegadoError else {
            return "unknown"
        }
        switch legadoError {
        case .emptyContent:
            return "empty_content"
        case .emptyToc:
            return "empty_toc"
        case .sourceNotFound:
            return "source_not_found"
        case .networkError:
            return "network_error"
        case .jsError:
            return "js_error"
        case .ruleParseError:
            return "rule_parse_error"
        case .decodingError:
            return "decoding_error"
        case .timeout:
            return "timeout"
        case .cancelled:
            return "cancelled"
        case .invalidData:
            return "invalid_data"
        }
    }

    private func enrichChapterDataURLIfNeeded(_ url: String, element: Any, title: String) -> String {
        guard url.hasPrefix("data:"),
              let comma = url.firstIndex(of: ",")
        else { return url }
        let prefix = String(url[..<comma])
        guard prefix.lowercased().contains(";base64") else { return url }

        let bodyAndOptions = String(url[url.index(after: comma)...])
        let bodyPart: String
        let optionsPart: String
        if let optionsIndex = bodyAndOptions.range(of: ",{") {
            bodyPart = String(bodyAndOptions[..<optionsIndex.lowerBound])
            optionsPart = String(bodyAndOptions[optionsIndex.lowerBound...])
        } else {
            bodyPart = bodyAndOptions
            optionsPart = ""
        }
        guard let raw = Data(base64Encoded: bodyPart),
              let json = try? JSONSerialization.jsonObject(with: raw) as? [String: Any]
        else { return url }

        var patched = json
        let hasItemID = (patched["item_id"] as? String)?.isEmpty == false
        let hasTitle = (patched["title"] as? String)?.isEmpty == false
        let hasSources = (patched["sources"] as? String)?.isEmpty == false

        if !hasItemID, let fallbackItemID = extractItemID(from: element), !fallbackItemID.isEmpty {
            patched["item_id"] = fallbackItemID
        }
        if !hasTitle, !title.isEmpty {
            patched["title"] = title
        }
        if !hasSources, let fallbackSource = extractSource(from: element), !fallbackSource.isEmpty {
            patched["sources"] = fallbackSource
        }

        guard let encoded = try? JSONSerialization.data(withJSONObject: patched) else { return url }
        let patchedBody = encoded.base64EncodedString()
        return "\(prefix),\(patchedBody)\(optionsPart)"
    }

    private func extractItemID(from element: Any) -> String? {
        if let map = element as? [String: Any] {
            return map["item_id"].flatMap(normalizeBridgeValue(_:))
        }
        if let map = element as? [AnyHashable: Any] {
            return map["item_id"].flatMap(normalizeBridgeValue(_:))
        }
        if let map = element as? NSDictionary {
            return map["item_id"].flatMap(normalizeBridgeValue(_:))
        }
        let text = String(describing: element)
        guard let regex = try? NSRegularExpression(pattern: "item_id\\\"?\\s*[:=]\\s*\\\"?([A-Za-z0-9_-]+)") else {
            return nil
        }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        guard let match = regex.firstMatch(in: text, range: range), match.numberOfRanges > 1 else {
            return nil
        }
        return ns.substring(with: match.range(at: 1))
    }

    private func extractSource(from element: Any) -> String? {
        if let map = element as? [String: Any] {
            if let source = map["source"].flatMap(normalizeBridgeValue(_:)) { return source }
            if let sources = map["sources"].flatMap(normalizeBridgeValue(_:)) { return sources }
        }
        if let map = element as? [AnyHashable: Any] {
            if let source = map["source"].flatMap(normalizeBridgeValue(_:)) { return source }
            if let sources = map["sources"].flatMap(normalizeBridgeValue(_:)) { return sources }
        }
        if let map = element as? NSDictionary {
            if let source = map["source"].flatMap(normalizeBridgeValue(_:)) { return source }
            if let sources = map["sources"].flatMap(normalizeBridgeValue(_:)) { return sources }
        }
        return nil
    }

    private func normalizeBridgeValue(_ value: Any) -> String? {
        if value is NSNull { return nil }
        if let str = value as? String {
            return stripOptionalWrapper(str)
        }
        if let num = value as? NSNumber {
            return num.stringValue
        }
        let text = String(describing: value)
        return stripOptionalWrapper(text)
    }

    private func stripOptionalWrapper(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("Optional("), trimmed.hasSuffix(")") else {
            return trimmed
        }
        let start = trimmed.index(trimmed.startIndex, offsetBy: 9)
        let end = trimmed.index(before: trimmed.endIndex)
        var inner = String(trimmed[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
        if inner.hasPrefix("\""), inner.hasSuffix("\""), inner.count >= 2 {
            inner.removeFirst()
            inner.removeLast()
        }
        return inner
    }
}
