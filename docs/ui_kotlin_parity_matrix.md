# UI Kotlin Parity Matrix

| Feature Area | Legado Kotlin Reference | Swift Core Support | UI Requirement | Status | Priority |
|---|---|---|---|---|---|
| Source list/load | source manager + BookSource list | Available | List/import/select sources | Partial | P0 |
| Source metadata | Source page basics | Available | Show source metadata/flags | Partial | P1 |
| Dynamic login rows (`loginUi`) | Source page login panel | `SourceLoginEngine.loadLoginRows` | Dynamic form rendering | Partial | P0 |
| Dynamic source actions (`sourceActions`) | Source action buttons | `loadSourceActionRows` + execute | Render/execute action buttons | Partial | P0 |
| Login execution | login JS flow | `executeLogin` | Submit + result + error | Partial | P0 |
| Action execution | button action flow | `executeSourceAction` | Action output + retry | Partial | P0 |
| Runtime state persistence | base source runtime semantics | `SourceRuntimeStateStore` | Runtime state panel | Partial | P0 |
| Runtime cookie behavior | cookie helper semantics | cookieMap bridge/request merge | Cookie visibility + health | Partial | P0 |
| Search flow | `WebBook` search | `BookSourceFlowEngine.search` | Search page/results | Partial | P0 |
| Detail flow | `BookInfo` | `detail` | Detail metadata panel | Partial | P0 |
| TOC flow | `BookChapterList` | `toc/chapters` | Chapter list/selection | Partial | P0 |
| Content flow | `BookContent` | `WebBookEngine.getContent` | Content display | Partial | P0 |
| Explore kinds | explore category flow | `ExploreKindsEngine` | Explore category page | Missing | P1 |
| Request preview | AnalyzeUrl introspection | Core+CLI support | UI request preview panel | Missing | P1 |
| Stage timeline | debug model | `BookSourceDebugEngine` | Stage timeline UI | Partial | P1 |
| HTTP trace viewer | debug traces | Available | Request/response detail UI | Partial | P1 |
| Raw payload viewer | debug rawSources | Available | Raw tabs by stage | Partial | P1 |
| Error mapping panel | normalized error codes | Available | User-facing failure panel | Partial | P1 |
| Export diagnostics | debug bundle export | Available data | Save/share diagnostics | Missing | P1 |
| State diff after action | source page-like feedback | Feasible from snapshots | Before/after diff UI | Missing | P1 |
| Compatibility report page | source capability checks | `BookSourceCompatibilityChecker` | UI report + risk flags | Missing | P2 |
| Multi-page content indicators | nextContentUrl logic | Core support | UI merged-page indicators | Missing | P2 |
| Accessibility/localization polish | app UX parity level | N/A | A11y/i18n pass | Missing | P2 |

## Milestone Checklist

## M1 (P0 baseline)
- [ ] Source list + source detail shell
- [ ] Dynamic login/actions rendering + execution
- [ ] Search -> detail -> toc -> content happy path
- [ ] Runtime state panel

## M2 (P1 diagnostics)
- [ ] Debug timeline + HTTP traces + raw payload tabs
- [ ] Request preview pane
- [ ] Error mapping panel
- [ ] Export diagnostics JSON
- [ ] State diff after action

## M3 (P2 parity polish)
- [ ] Compatibility report page
- [ ] Content pipeline advanced indicators
- [ ] Accessibility and localization polish
