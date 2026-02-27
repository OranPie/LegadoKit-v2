import Foundation
import SwiftSoup

/// Port of Legado's AnalyzeByJSoup — CSS selector based content extraction
public final class AnalyzeByCSS {
    private let element: Element

    public init(_ content: Any) throws {
        if let el = content as? Element {
            self.element = el
        } else if let doc = content as? Document {
            self.element = doc
        } else {
            let str = content as? String ?? String(describing: content)
            self.element = try SwiftSoup.parse(str)
        }
    }

    // MARK: - getString

    public func getString(_ ruleStr: String) -> String {
        let list = getStringList(ruleStr)
        return list.joined(separator: "\n")
    }

    public func getString0(_ ruleStr: String) -> String {
        let list = getStringList(ruleStr)
        return list.first ?? ""
    }

    // MARK: - getStringList

    public func getStringList(_ ruleStr: String) -> [String] {
        let sourceRule = CSSSourceRule(ruleStr)
        let elementsRule = sourceRule.elementsRule
        guard !elementsRule.isEmpty else { return [] }

        let analyzer = RuleAnalyzer(elementsRule)
        let rules = analyzer.splitRule("&&", "||", "%%")

        var resultLists: [[String]] = []
        for r in rules {
            let list: [String]
            if sourceRule.isCSSMode {
                list = getResultLastForCSSMode(r)
            } else {
                list = getResultList(r)
            }
            if !list.isEmpty {
                resultLists.append(list)
                if analyzer.elementsType == "||" {
                    break
                }
            }
        }

        guard !resultLists.isEmpty else { return [] }
        if analyzer.elementsType == "%%" {
            return interleaveStringLists(resultLists)
        }
        return resultLists.flatMap { $0 }
    }

    // MARK: - getElements

    public func getElements(_ ruleStr: String) -> [Element] {
        return getElements(element, rule: ruleStr)
    }

    // MARK: - Internal

    private func getElements(_ temp: Element?, rule: String) -> [Element] {
        guard let temp, !rule.isEmpty else { return [] }

        let sourceRule = CSSSourceRule(rule)
        let elementsRule = sourceRule.elementsRule
        guard !elementsRule.isEmpty else { return [] }

        let analyzer = RuleAnalyzer(elementsRule)
        let rules = analyzer.splitRule("&&", "||", "%%")

        var elementLists: [[Element]] = []
        if sourceRule.isCSSMode {
            for r in rules {
                let selected = (try? temp.select(r).array()) ?? []
                elementLists.append(selected)
                if !selected.isEmpty && analyzer.elementsType == "||" {
                    break
                }
            }
        } else {
            for r in rules {
                let rsRule = RuleAnalyzer(r)
                rsRule.trim()
                let segments = rsRule.splitRule("@")

                let selected: [Element]
                if segments.count > 1 {
                    var current: [Element] = [temp]
                    for segment in segments {
                        var next: [Element] = []
                        for el in current {
                            next.append(contentsOf: getElements(el, rule: segment))
                        }
                        current = next
                    }
                    selected = current
                } else {
                    selected = ElementsSingle().getElementsSingle(temp, r)
                }

                elementLists.append(selected)
                if !selected.isEmpty && analyzer.elementsType == "||" {
                    break
                }
            }
        }

        guard !elementLists.isEmpty else { return [] }
        if analyzer.elementsType == "%%" {
            return interleaveElementLists(elementLists)
        }
        return elementLists.flatMap { $0 }
    }

    private func getResultList(_ ruleStr: String) -> [String] {
        guard !ruleStr.isEmpty else { return [] }

        var elements: [Element] = [element]

        let rule = RuleAnalyzer(ruleStr)
        rule.trim()
        let rules = rule.splitRule("@")
        guard !rules.isEmpty else { return [] }

        let last = rules.count - 1
        if last > 0 {
            for i in 0..<last {
                var selected: [Element] = []
                for el in elements {
                    selected.append(contentsOf: ElementsSingle().getElementsSingle(el, rules[i]))
                }
                elements = selected
            }
        }

        guard !elements.isEmpty else { return [] }
        return extractAttr(from: Elements(elements), attr: rules[last])
    }

    private func getResultLastForCSSMode(_ ruleStr: String) -> [String] {
        guard let atIndex = ruleStr.lastIndex(of: "@") else { return [] }
        let selector = String(ruleStr[..<atIndex])
        let attr = String(ruleStr[ruleStr.index(after: atIndex)...])
        let selected = (try? element.select(selector)) ?? Elements()
        return extractAttr(from: selected, attr: attr)
    }

    private func interleaveStringLists(_ lists: [[String]]) -> [String] {
        let maxLen = lists.map(\.count).max() ?? 0
        var results: [String] = []
        for i in 0..<maxLen {
            for list in lists where i < list.count {
                results.append(list[i])
            }
        }
        return results
    }

    private func interleaveElementLists(_ lists: [[Element]]) -> [Element] {
        let maxLen = lists.map(\.count).max() ?? 0
        var results: [Element] = []
        for i in 0..<maxLen {
            for list in lists where i < list.count {
                results.append(list[i])
            }
        }
        return results
    }

    // MARK: - Attribute Extraction

    private func extractAttr(from elements: Elements, attr: String) -> [String] {
        var results: [String] = []
        var seenAttributes = Set<String>()
        for el in elements.array() {
            let value: String
            switch attr.lowercased() {
            case "text", "":
                value = (try? el.text()) ?? ""
            case "textnodes":
                let textNodes = el.textNodes()
                    .map { $0.text().trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                value = textNodes.joined(separator: "\n")
            case "owntext":
                value = el.ownText()
            case "html":
                value = (try? el.html()) ?? ""
            case "outerhtml", "all":
                value = (try? el.outerHtml()) ?? ""
            case "tag":
                value = el.tagName()
            default:
                let attrValue = (try? el.attr(attr)) ?? ""
                let trimmedAttr = attrValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmedAttr.isEmpty || seenAttributes.contains(trimmedAttr) {
                    continue
                }
                seenAttributes.insert(trimmedAttr)
                value = trimmedAttr
            }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { results.append(trimmed) }
        }
        return results
    }
}

// MARK: - ElementsSingle — Port of Legado's index parsing

private struct CSSSourceRule {
    let isCSSMode: Bool
    let elementsRule: String

    init(_ ruleStr: String) {
        if ruleStr.lowercased().hasPrefix("@css:") {
            self.isCSSMode = true
            self.elementsRule = String(ruleStr.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            self.isCSSMode = false
            self.elementsRule = ruleStr
        }
    }
}

/// Represents a parsed index: either a single int or a range (start:end:step)
enum IndexEntry {
    case single(Int)
    case range(start: Int?, end: Int?, step: Int)
}

/// Port of Legado's ElementsSingle — parses index notation from CSS rules
/// Supports: `rule.0`, `rule!-1`, `rule.0:3`, `rule[0]`, `rule[0:3:2]`, `rule[0,-1]`
final class ElementsSingle {
    var split: String = "."
    var beforeRule: String = ""
    var indexDefault: [Int] = []
    var indexes: [IndexEntry] = []

    func getElementsSingle(_ temp: Element, _ rule: String) -> [Element] {
        findIndexSet(rule)

        var elements: [Element]
        if beforeRule.isEmpty {
            elements = temp.children().array()
        } else {
            let rules = beforeRule.components(separatedBy: ".")
            switch rules.first {
            case "children":
                elements = temp.children().array()
            case "class" where rules.count > 1:
                elements = (try? temp.getElementsByClass(rules[1]).array()) ?? []
            case "tag" where rules.count > 1:
                elements = (try? temp.getElementsByTag(rules[1]).array()) ?? []
            case "id" where rules.count > 1:
                elements = (try? temp.select("#\(rules[1])").array()) ?? []
            case "text" where rules.count > 1:
                elements = (try? temp.getElementsContainingOwnText(rules[1]).array()) ?? []
            default:
                elements = (try? temp.select(beforeRule).array()) ?? []
            }
        }

        let len = elements.count
        guard len > 0 else { return [] }

        let lastIndexes = indexDefault.isEmpty ? (indexes.count - 1) : (indexDefault.count - 1)
        var selectedIndexes: [Int] = []
        var seen = Set<Int>()

        if indexes.isEmpty {
            if lastIndexes >= 0 {
                for ix in stride(from: lastIndexes, through: 0, by: -1) {
                    let it = indexDefault[ix]
                    if it >= 0 && it < len {
                        if seen.insert(it).inserted { selectedIndexes.append(it) }
                    } else if it < 0 && len >= -it {
                        let idx = it + len
                        if seen.insert(idx).inserted { selectedIndexes.append(idx) }
                    }
                }
            }
        } else {
            if lastIndexes >= 0 {
                for ix in stride(from: lastIndexes, through: 0, by: -1) {
                    switch indexes[ix] {
                    case .single(let it):
                        if it >= 0 && it < len {
                            if seen.insert(it).inserted { selectedIndexes.append(it) }
                        } else if it < 0 && len >= -it {
                            let idx = it + len
                            if seen.insert(idx).inserted { selectedIndexes.append(idx) }
                        }

                    case .range(let startX, let endX, let stepX):
                        var start = startX ?? 0
                        if start < 0 { start += len }

                        var end = endX ?? (len - 1)
                        if end < 0 { end += len }

                        if (start < 0 && end < 0) || (start >= len && end >= len) {
                            continue
                        }
                        if start >= len { start = len - 1 }
                        else if start < 0 { start = 0 }
                        if end >= len { end = len - 1 }
                        else if end < 0 { end = 0 }

                        if start == end || stepX >= len {
                            if seen.insert(start).inserted { selectedIndexes.append(start) }
                            continue
                        }

                        let step = stepX > 0 ? stepX : ((-stepX < len) ? stepX + len : 1)
                        if end > start {
                            for i in stride(from: start, through: end, by: step) {
                                if seen.insert(i).inserted { selectedIndexes.append(i) }
                            }
                        } else {
                            for i in stride(from: start, through: end, by: -step) {
                                if seen.insert(i).inserted { selectedIndexes.append(i) }
                            }
                        }
                    }
                }
            }
        }

        if split == "!" {
            if selectedIndexes.isEmpty { return elements }
            let exclude = Set(selectedIndexes)
            return elements.enumerated().compactMap { exclude.contains($0.offset) ? nil : $0.element }
        }
        if split == "." {
            return selectedIndexes.compactMap { $0 >= 0 && $0 < len ? elements[$0] : nil }
        }
        return elements
    }

    func findIndexSet(_ rule: String) {
        split = "."
        beforeRule = ""
        indexDefault.removeAll(keepingCapacity: true)
        indexes.removeAll(keepingCapacity: true)

        let rus = rule.trimmingCharacters(in: .whitespaces)
        guard !rus.isEmpty else {
            split = " "
            return
        }
        let chars = Array(rus)
        var len = chars.count
        var curMinus = false
        var curList: [Int?] = []
        var l = ""

        let head = chars.last == "]" // bracket-style index

        if head {
            // Bracket-style: rule[index...]
            len -= 1 // skip trailing ']'

            while len > 0 {
                len -= 1
                let rl = chars[len]
                if rl == " " { continue }

                if rl >= "0" && rl <= "9" {
                    l = String(rl) + l
                } else if rl == "-" {
                    curMinus = true
                } else {
                    let curInt: Int? = l.isEmpty ? nil : (curMinus ? -Int(l)! : Int(l)!)

                    if rl == ":" {
                        curList.append(curInt)
                    } else {
                        if curList.isEmpty {
                            guard let curInt = curInt else { break } // not an index
                            indexes.append(.single(curInt))
                        } else {
                            let step = curList.count == 2 ? (curList.first! ?? 1) : 1
                            indexes.append(.range(start: curInt, end: curList.last!, step: step))
                            curList.removeAll()
                        }

                        if rl == "!" {
                            split = "!"
                            // Skip spaces
                            while len > 0 {
                                len -= 1
                                if chars[len] != " " { break }
                            }
                        }

                        if rl == "[" || (split == "!" && chars[len] == "[") {
                            beforeRule = String(chars[0..<len])
                            return
                        }

                        if rl != "," { break } // not an index structure
                    }

                    l = ""
                    curMinus = false
                }
            }
        } else {
            // Dot/bang notation: rule.0, rule!-1, rule.0:3
            while len > 0 {
                len -= 1
                let rl = chars[len]
                if rl == " " { continue }

                if rl >= "0" && rl <= "9" {
                    l = String(rl) + l
                } else if rl == "-" {
                    curMinus = true
                } else {
                    if rl == "!" || rl == "." || rl == ":" {
                        guard let n = Int(l) else { break }
                        indexDefault.append(curMinus ? -n : n)

                        if rl != ":" {
                            split = String(rl)
                            beforeRule = String(chars[0..<len])
                            return
                        }
                    } else {
                        break
                    }

                    l = ""
                    curMinus = false
                }
            }
        }

        // No index found — treat entire rule as selector
        split = " "
        beforeRule = rus
    }
}
