# UI Debug Spec

## Debug Inputs
- Source selection
- Mode key (`search keyword`, `book url`, `toc key`, `content key`)
- Optional auth form/action pre-step

## Debug Outputs
- `success`
- `errorCode`
- `events[]`
- `stageDetails[]`
- `httpTraces[]`
- `rawSources`
- `interactionState`

## Recommended UI Layout
1. Header
   - success/error chip
   - error code chip
   - elapsed time
2. Stage timeline
   - cards for search/detail/toc/content
   - itemCount + sample
3. Traces
   - list row: stage/method/status/url
   - detail: request headers/body preview + response preview
4. Raw payload tabs
   - search
   - detail
   - toc
   - content
5. Runtime snapshot tab
   - sourceVariable/login/header/cookies/kv

## Filtering
- Stage filter
- Status filter (2xx/4xx/5xx/other)
- Text filter over URL + preview

## Export
Export JSON with:
- input key
- full debug result
- timestamp
- source key

## UX Notes
- Keep previews truncated with copy-full button.
- Make URL fields horizontally scrollable/copyable.
- Preserve last debug result until next run completes.
