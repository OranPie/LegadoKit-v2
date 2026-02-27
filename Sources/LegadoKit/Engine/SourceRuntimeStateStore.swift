import Foundation

public struct SourceRuntimeState: Sendable, Codable {
    public var sourceVariable: String
    public var loginInfo: String
    public var loginHeader: String
    public var cookieMap: [String: String]
    public var kv: [String: String]
    public var autoLoginAttempted: Bool?
    public var autoLoginSucceeded: Bool?
    public var lastErrorCode: String

    public init(sourceVariable: String = "",
                loginInfo: String = "",
                loginHeader: String = "",
                cookieMap: [String: String] = [:],
                kv: [String: String] = [:],
                autoLoginAttempted: Bool? = nil,
                autoLoginSucceeded: Bool? = nil,
                lastErrorCode: String = "") {
        self.sourceVariable = sourceVariable
        self.loginInfo = loginInfo
        self.loginHeader = loginHeader
        self.cookieMap = cookieMap
        self.kv = kv
        self.autoLoginAttempted = autoLoginAttempted
        self.autoLoginSucceeded = autoLoginSucceeded
        self.lastErrorCode = lastErrorCode
    }
}

public final class SourceRuntimeStateStore: @unchecked Sendable {
    public static let shared = SourceRuntimeStateStore()

    private var store: [String: SourceRuntimeState] = [:]
    private let lock = NSLock()

    private init() {}

    public func snapshot(sourceKey: String) -> SourceRuntimeState {
        lock.lock()
        defer { lock.unlock() }
        return store[sourceKey] ?? SourceRuntimeState()
    }

    public func merge(sourceKey: String, state: SourceRuntimeState) {
        lock.lock()
        defer { lock.unlock() }
        var current = store[sourceKey] ?? SourceRuntimeState()
        if !state.sourceVariable.isEmpty || current.sourceVariable.isEmpty {
            current.sourceVariable = state.sourceVariable
        }
        if !state.loginInfo.isEmpty || current.loginInfo.isEmpty {
            current.loginInfo = state.loginInfo
        }
        if !state.loginHeader.isEmpty || current.loginHeader.isEmpty {
            current.loginHeader = state.loginHeader
        }
        current.cookieMap.merge(state.cookieMap) { _, new in new }
        if let attempted = state.autoLoginAttempted {
            current.autoLoginAttempted = attempted
        }
        if let succeeded = state.autoLoginSucceeded {
            current.autoLoginSucceeded = succeeded
        }
        if !state.lastErrorCode.isEmpty || current.lastErrorCode.isEmpty {
            current.lastErrorCode = state.lastErrorCode
        }
        current.kv.merge(state.kv) { _, new in new }
        store[sourceKey] = current
    }

    public func set(sourceKey: String, state: SourceRuntimeState) {
        lock.lock()
        defer { lock.unlock() }
        store[sourceKey] = state
    }

    public func clear(sourceKey: String) {
        lock.lock()
        defer { lock.unlock() }
        store.removeValue(forKey: sourceKey)
    }

    public func mutate(sourceKey: String, _ body: (inout SourceRuntimeState) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        var current = store[sourceKey] ?? SourceRuntimeState()
        body(&current)
        store[sourceKey] = current
    }

    public func snapshotAll() -> [String: SourceRuntimeState] {
        lock.lock()
        defer { lock.unlock() }
        return store
    }

    public func replaceAll(_ values: [String: SourceRuntimeState]) {
        lock.lock()
        defer { lock.unlock() }
        store = values
    }
}
