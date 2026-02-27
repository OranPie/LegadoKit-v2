# LegadoKit UI Plan (Aligned with Legado Kotlin)

## Goals
- Build a dynamic BookSource UI aligned with Legado Kotlin source-page behavior.
- Drive interactions from source JSON/rules/runtime state (no source-specific hardcoding).
- Support full operational chain: login/actions -> search -> detail -> toc -> content -> debug.

## Kotlin Parity Targets
- Kotlin refs: `WebBook.kt`, `BookInfo.kt`, `BookChapterList.kt`, `BookContent.kt`, `AnalyzeUrl.kt`, `AnalyzeRule.kt`.
- Swift core refs: `WebBookEngine`, `AnalyzeUrl`, `AnalyzeRule`, `SourceLoginEngine`, `BookSourceDebugEngine`, `SourceRuntimeStateStore`.

## Information Architecture
1. Source List
   - Import/list/select sources.
   - Status chips: login present, last error code, enabled flags.
2. Source Detail (main BookSource page)
   - Metadata section.
   - Runtime State section.
   - Dynamic Interaction section (`loginUi` + `sourceActions`).
   - Flow tools (search/detail/toc/content).
3. Search/Explore
   - Keyword/page/category entry and result cards.
4. Book Detail + TOC
   - Metadata + chapter list + content fetch.
5. Debug Console
   - Stage timeline + traces + raw payload tabs + runtime snapshot.

## Dynamic Interaction Requirements
- Render controls by row type (text/password/button; extensible for other types).
- Execute actions via `SourceLoginEngine`.
- Immediately refresh and show runtime-state deltas after each action.
- URL actions: open/copy choices; JS actions: execute and show output/error.

## Runtime State UX
Display and copyable JSON for:
- `sourceVariable`
- `loginInfo`/`loginHeader` presence
- `cookieMap` keys/count
- `kv` keys
- `lastErrorCode`

Tools:
- Refresh state
- Clear source state
- Copy diagnostics bundle

## Debug UX
- Stage cards: search, detail, toc, content.
- HTTP trace list with request/response preview.
- Raw source tabs: search/detail/toc/content.
- Error panel with normalized code and failing stage.
- Export debug JSON.

## Implementation Phases
1. Foundation UI shell + service wiring.
2. Dynamic login/actions panel.
3. Search/detail/toc/content flow pages.
4. Debug console embedding.
5. Diagnostics/export/state diff polish.

## Acceptance Criteria
- Any valid source JSON can be operated end-to-end from UI without source-specific logic.
- Dynamic actions mutate runtime state and UI reflects changes immediately.
- Search/detail/toc/content paths work with visible debug context.
- Failures are diagnosable from UI without CLI.
