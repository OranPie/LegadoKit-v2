# UI State Contract

## Runtime State Model
Source key scoped state (from `SourceRuntimeStateStore`):

- `sourceVariable: String`
- `loginInfo: String`
- `loginHeader: String`
- `cookieMap: [String: String]`
- `kv: [String: String]`
- `autoLoginAttempted: Bool?`
- `autoLoginSucceeded: Bool?`
- `lastErrorCode: String`

## UI Read Rules
- Always treat missing/empty as valid state, not error.
- Prefer derived chips for quick status:
  - has login info/header
  - cookie count
  - kv count
  - last error code

## UI Write/Mutation Sources
- Login/action execution (`SourceLoginEngine`) mutates runtime state.
- Flow/debug execution mutates runtime state (cookies/kv/error codes).
- Clear-state action resets source-scoped state.

## Refresh Triggers
Refresh runtime state after:
1. login execute
2. source action execute
3. search/detail/toc/content runs
4. debug run completion

## Diagnostic Snapshot Bundle (for UI export)
Recommended fields:
- source identity: key/name
- runtime state snapshot
- last operation context
- debug stage details
- trace previews
- normalized error code

## Safety/Display Rules
- Redact obvious credential-like fields in UI copy/export views.
- Keep raw payload panes collapsed by default if large.
- Avoid mutating runtime state directly from UI except explicit clear/reset actions.
