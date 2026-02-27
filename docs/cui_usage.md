# Legado CUI Usage

Use the CUI executable for command-line interaction:

```bash
# interactive mode (TTY required)
swift run legado-cui interactive [source-input]

# or start interactive mode directly (when running in a real terminal)
swift run legado-cui
```

## Common Commands

```bash
# load/list source entries (from file/url/multi)
swift run legado-cui load <source-input>
swift run legado-cui list-sources <source-input>

# compatibility
swift run legado-cui compat <source-input>

# load login UI rows
swift run legado-cui login-ui <source-input> [index]

# run login
swift run legado-cui login <source-input> <form-json> [index]

# search/detail/toc/content chain debug
swift run legado-cui debug <source-input> <key> [index]

# login + optional action + debug in one process
swift run legado-cui debug-auth <source-input> <key> <form-json> [action-js] [index]

# pure flows
swift run legado-cui search <source-input> <keyword> [page] [index]
swift run legado-cui detail <source-input> <book-url> [index]
swift run legado-cui toc <source-input> <book-url> [toc-url] [index]
```

## source-input format

- Local file: `./sources.json`
- URL source: `https://example.com/source.json`
- Multi source (file/url mix): `./a.json;https://example.com/b.json;./c.json`

## Interactive keys

- `Up/Down` (or `k/j`): move menu
- `Enter`: run selected action
- `q`: quit

## Notes
- `legado-cli` remains available for compatibility.
- Prefer `legado-cui` for new scripts and command-line workflows.
