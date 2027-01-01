<picture>
  <source media="(prefers-color-scheme: dark)" srcset="static/logo.svg">
  <img src="static/logo-light.svg" width="193" height="64" alt="Ruto">
</picture>

# Ruto documentation

[Install the Ruto CLI](content/installation.md) and [run your first task](content/guide.md).

Run `hwaro serve` from this directory and open [Ruto](http://127.0.0.1:3000/). The homepage and documentation use Ember, the orange felt octopus. They open in dark mode and share the reader's theme preference.

The public site is [ruto.hahwul.com](https://ruto.hahwul.com/).
[Hwaro CI/CD](../.github/workflows/hwaro.yml) builds documentation changes on pull
requests and deploys changes on `main` to GitHub Pages. It also supports manual
runs. Production builds use `config.toml` and `static/CNAME`; local `hwaro serve`
uses the development server address. Point the domain's DNS CNAME to
`hahwul.github.io` and enable HTTPS in the repository's Pages settings once the
certificate is ready.

The [symbol](static/favicon.svg), [white wordmark](static/logo.svg), [black wordmark](static/logo-light.svg), [mascot](static/art/ember.webp) and [link preview](static/art/ember-card.png) ship with regular builds. The SVGs have transparent backgrounds. Use the white lettering on dark surfaces and the black lettering on light surfaces.

The shared palette and lettering live in `static/styles/ember.css`. The homepage uses `templates/partials/ember.html` and `static/styles/ember-home.css`. Use `toc = true` in the front matter for longer articles. The code block labels come from the Markdown fence names `sh`, `rutofile` and `output`.

## Working on the site

Run `hwaro build` for a local build in `public/`. Use `--base-url` to preview a different origin or path. There is no JavaScript build step. The site serves its fonts, icons and illustrations locally.

Code examples are highlighted at build time. `lexers/rutofile.xml` adds task
headers, tool and file conditions, dependencies and shell bodies to Hwaro's
built-in language support. `static/assets/css/highlight/ruto.min.css` provides light and dark
colors. Keep the fence language (`sh`, `rutofile`, `crystal` or `output`) so the
snippet label and copy button continue to work. Terminal output stays plain.

After building, run `hwaro tool check-links --html` to check navigation and
heading anchors. The Pages workflow runs this check before deployment. Use
`hwaro tool check-links` to check external links in Markdown too.

The simulator in `templates/partials/demo.html` displays captured Ruto output. If you edit its Rutofile, save the displayed snippet as `Rutofile` in a temporary directory and refresh `static/build-plans.json` using `ruto --dry-run --tools crystal,shards,docker build` for each subset. Use `--tools ''` for the empty set. The page never executes a shell.

Geist, Geist Mono and Fredoka use the SIL Open Font License. Tabler Icons uses the MIT license. License files are included under `static/`.
