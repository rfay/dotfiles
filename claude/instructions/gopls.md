# The gopls MCP server

How to work in Go with the gopls MCP server. Use these tools when the server
is connected and `go_workspace` shows a Go module or workspace.

## Reading Go code

- `go_workspace`: the module or workspace layout. Call it once, the first time
  a session works on Go code.
- `go_search`: fuzzy symbol search, for when you don't know a name or its
  location. Results include vendored packages, so in a repository with
  `vendor/`, grep in the project's own directories may be quicker.
  Example: `go_search({"query":"server"})`
- `go_file_context`: what a file uses from other files in its package. Use it
  when you need those dependencies. Its output is long (it prints every
  referenced declaration in full), so skip it when the file is clear on its own.
  Example: `go_file_context({"file":"/path/to/server.go"})`
- `go_package_api`: a package's exported API, useful for dependencies and for
  other packages in the same repository.
  Example: `go_package_api({"packagePaths":["example.com/internal/storage"]})`

## Editing Go code

1. Read the relevant code first.
2. Before changing a symbol's definition, find its references with
   `go_symbol_references` and read the callers that may need changes. Unlike
   grep, it doesn't match longer names that share a prefix.
   Example: `go_symbol_references({"file":"/path/to/server.go","symbol":"Server.Run"})`
3. To rename a symbol, use `go_rename_symbol`, which returns edits for every
   file that uses it.
4. Make the edits, including those the references call for.
5. Check the edited files with `go_diagnostics`. Apply suggested fixes after
   reviewing them, and run it again. Hint and info diagnostics can be ignored
   when they aren't relevant. gopls can lag behind the files on disk, so the
   repository's build or test command has the final word.
   Example: `go_diagnostics({"files":["/path/to/server.go"]})`
6. After adding or updating dependencies in `go.mod`, run
   `go_vulncheck({"pattern":"./..."})`.
7. Once diagnostics are clean, run the tests for the packages you changed, not
   `go test ./...` unless asked.
