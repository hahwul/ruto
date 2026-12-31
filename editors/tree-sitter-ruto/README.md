# Tree-sitter for Rutofile

Run `tree-sitter generate` and `tree-sitter test` in this directory with
Tree-sitter CLI 0.27. The generated parser lives in `src/`. The grammar
recognizes task declarations, conditions, prerequisites, state checks,
comments and shell commands. Install the highlight and Bash injection
queries in `queries/` using your editor's Tree-sitter configuration.

Run `tree-sitter parse ../../Rutofile` to inspect a real syntax tree.
The CLI recognizes `Rutofile`, `rutofile`, `RUTOFILE` and the `.ruto` suffix.
For other spellings, use `tree-sitter highlight --scope source.ruto RuToFiLe`
or associate the filename with the `ruto` language in your editor.
Use `ruto --lint` for semantic checks such as cycles and repeated conditions.
