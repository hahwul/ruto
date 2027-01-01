# Ruto documentation

Run Hwaro from `docs/`. See [README.md](README.md) for the Ember layout, syntax highlighting and instructions for refreshing the build simulator.

- Keep the front matter delimiters matched. Existing pages use TOML with `+++`. Validate the front matter and `config.toml` after edits.
- Use `page.extra.field` for custom metadata and prefix internal template URLs with `{{ base_url }}`.
- Keep template autoescaping enabled. Escape user content with `| e` and reserve `| safe` for trusted HTML. Render page content with `{{ content }}`.
- Run `hwaro build` and `hwaro tool check-links --html` to check pages and anchors.
- Preview changes with `hwaro serve` before committing.
