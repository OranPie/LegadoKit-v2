import Foundation

// MARK: - RuleDataProtocol

public protocol RuleDataProtocol: Sendable {
    var variable: String? { get set }
    mutating func putVariable(key: String, value: String?)
    func getVariable(key: String) -> String?
}

extension RuleDataProtocol {
    public func getVariableMap() -> [String: String] {
        guard let v = variable,
              let data = v.data(using: .utf8),
              let map = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return map
    }

    public mutating func putVariable(key: String, value: String?) {
        var map = getVariableMap()
        if let v = value { map[key] = v } else { map.removeValue(forKey: key) }
        variable = (try? String(data: JSONEncoder().encode(map), encoding: .utf8)) ?? "{}"
    }

    public func getVariable(key: String) -> String? {
        return getVariableMap()[key]
    }
}

// MARK: - BaseSourceProtocol

public protocol BaseSourceProtocol: Sendable {
    var concurrentRate: String? { get }
    var header: String? { get }
    var loginUrl: String? { get }
    var loginUi: String? { get }
    var enabledCookieJar: Bool? { get }
    var jsLib: String? { get }
    func getTag() -> String
    func getKey() -> String
    func getHeaderMap() -> [String: String]
}

extension BaseSourceProtocol {
    public func getHeaderMap() -> [String: String] {
        HeaderRuleResolver.resolve(header: header, source: self)
    }
}

// MARK: - BaseBookProtocol

public protocol BaseBookProtocol: RuleDataProtocol {
    var name: String { get set }
    var author: String { get set }
    var bookUrl: String { get set }
    var kind: String? { get set }
    var wordCount: String? { get set }
}
