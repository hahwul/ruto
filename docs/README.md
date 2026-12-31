# Ruto documentation

Run `hwaro serve` from this directory and open [Ruto](http://127.0.0.1:3000/). The home page and reading pages share the Junction palette and theme preference.

The alternative landing pages are drafts. Use `hwaro serve --drafts` and open [the comparison view](http://127.0.0.1:3000/compare/) to revisit them.

| Concept | Path | Focus |
| --- | --- | --- |
| A · Junction | `/` | A highlighted road through a highway interchange and an interactive route example |
| B · Signal | `/signal/` | A pixel-art landscape and a terminal-style build preview |
| C · Switch | `/switch/` | A documentation sidebar and runnable examples in four languages |

## Working on the site

Run `hwaro build` for a local build in `public/`. Use `--base-url` to preview a different origin or path. There is no JavaScript build step. The site serves its fonts, icons and illustrations locally.

The simulator in `templates/partials/demo.html` displays captured Ruto output. If you edit its Rutofile, save the displayed snippet as `Rutofile` in a temporary directory and refresh `static/build-plans.json` using `ruto --dry-run --tools crystal,shards,docker build` for each subset. Use `--tools ''` for the empty set. The page never executes a shell.

The illustrations were generated for these previews. Geist, Geist Mono and Jersey 10 use the SIL Open Font License. Tabler Icons uses the MIT license. License files are included under `static/`.
