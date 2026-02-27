# Legado CUI Usage

Use the CUI executable for command-line interaction:

```bash
swift run legado-cui
```

## Common Commands

```bash
# compatibility
swift run legado-cui compat <source-json-file>

# load login UI rows
swift run legado-cui login-ui <source-json-file> [index]

# run login
swift run legado-cui login <source-json-file> <form-json> [index]

# search/detail/toc/content chain debug
swift run legado-cui debug <source-json-file> <key> [index]

# login + optional action + debug in one process
swift run legado-cui debug-auth <source-json-file> <key> <form-json> [action-js] [index]

# pure flows
swift run legado-cui search <source-json-file> <keyword> [page] [index]
swift run legado-cui detail <source-json-file> <book-url> [index]
swift run legado-cui toc <source-json-file> <book-url> [toc-url] [index]
```

## Notes
- `legado-cli` remains available for compatibility.
- Prefer `legado-cui` for new scripts and command-line workflows.
