import Foundation

/// Global runtime helpers aligned with Legado BaseSource state semantics.
public enum SourceRuntimeAPI {

    // MARK: - Login Info

    public static func getLoginInfo(sourceKey: String) -> String {
        SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey).loginInfo
    }

    public static func getLoginInfoMap(sourceKey: String) -> [String: String] {
        decodeMap(getLoginInfo(sourceKey: sourceKey))
    }

    public static func putLoginInfo(sourceKey: String, info: String) {
        SourceRuntimeStateStore.shared.merge(
            sourceKey: sourceKey,
            state: SourceRuntimeState(loginInfo: info)
        )
    }

    public static func removeLoginInfo(sourceKey: String) {
        var state = SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey)
        state.loginInfo = ""
        SourceRuntimeStateStore.shared.set(sourceKey: sourceKey, state: state)
    }

    // MARK: - Login Header

    public static func getLoginHeader(sourceKey: String) -> String {
        SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey).loginHeader
    }

    public static func getLoginHeaderMap(sourceKey: String) -> [String: String] {
        decodeMap(getLoginHeader(sourceKey: sourceKey))
    }

    public static func putLoginHeader(sourceKey: String, header: String) {
        SourceRuntimeStateStore.shared.merge(
            sourceKey: sourceKey,
            state: SourceRuntimeState(loginHeader: header)
        )
    }

    public static func removeLoginHeader(sourceKey: String) {
        var state = SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey)
        state.loginHeader = ""
        SourceRuntimeStateStore.shared.set(sourceKey: sourceKey, state: state)
    }

    // MARK: - Source Variable / KV

    public static func getVariable(sourceKey: String) -> String {
        SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey).sourceVariable
    }

    public static func setVariable(sourceKey: String, variable: String) {
        SourceRuntimeStateStore.shared.merge(
            sourceKey: sourceKey,
            state: SourceRuntimeState(sourceVariable: variable)
        )
    }

    public static func getValue(sourceKey: String, key: String) -> String {
        SourceRuntimeStateStore.shared.snapshot(sourceKey: sourceKey).kv[key] ?? ""
    }

    @discardableResult
    public static func putValue(sourceKey: String, key: String, value: String) -> String {
        SourceRuntimeStateStore.shared.merge(
            sourceKey: sourceKey,
            state: SourceRuntimeState(kv: [key: value])
        )
        return value
    }

    private static func decodeMap(_ json: String) -> [String: String] {
        guard !json.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let data = json.data(using: .utf8),
              let map = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return map
    }
}
