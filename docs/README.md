<picture>
  <source media="(prefers-color-scheme: dark)" srcset="static/logo.svg">
  <img src="static/logo-light.svg" width="193" height="64" alt="Ruto">
</picture>

# Ruto documentation

Run `hwaro serve` from this directory and open [Ruto](http://127.0.0.1:3000/). The homepage and documentation use Ember, the orange felt octopus from study 22. They open in dark mode and share the reader's theme preference.

The public site is [ruto.hahwul.com](https://ruto.hahwul.com/).
[Hwaro CI/CD](../.github/workflows/hwaro.yml) builds documentation changes on pull
requests and deploys changes on `main` to GitHub Pages. It also supports manual
runs. Production builds use `config.toml` and `static/CNAME`; local `hwaro serve`
uses the development server address. Point the domain's DNS CNAME to
`hahwul.github.io` and enable HTTPS in the repository's Pages settings once the
certificate is ready.

The [symbol](static/favicon.svg), [white wordmark](static/logo.svg), [black wordmark](static/logo-light.svg) [mascot](static/art/ember.webp) and [link preview](static/art/ember-card.png) ship with regular builds. The SVGs have transparent backgrounds. Use the white lettering on dark surfaces and the black lettering on light surfaces.

The shared palette and lettering live in `static/styles/ember.css`. The homepage uses `templates/partials/ember.html` and `static/styles/ember-home.css`. Use `toc = true` in the front matter for longer articles. The code block labels come from the Markdown fence names `sh`, `rutofile` and `output`.

## Earlier landing pages

The alternative landing pages are drafts. Use `hwaro serve --drafts` and open [the comparison view](http://127.0.0.1:3000/compare/) to revisit them.

| Concept | Path | Focus |
| --- | --- | --- |
| A · Junction | `/junction/` | A highlighted road through a highway interchange and an interactive route example |
| B · Signal | `/signal/` | A pixel-art landscape and a terminal-style build preview |
| C · Switch | `/switch/` | A documentation sidebar and runnable examples in four languages |

## Logo and homepage studies

Run `hwaro serve --drafts` and open [Design studies](http://127.0.0.1:3000/concepts/). The gallery opens with **Wool · Dark**. Pick a design, then use the arrows to switch between Pearl and Ember. The toolbar shows the full website, a 390 px mobile preview or the logo. Use **11–20** for the [original Wool](http://127.0.0.1:3000/concepts/#wool), **01–10** for the first set or **All designs** for the full collection.

The two variations of Wool open in dark mode. [Pearl](http://127.0.0.1:3000/concepts/#pearl) uses a white mascot and [Ember](http://127.0.0.1:3000/concepts/#ember) keeps it orange. Their backgrounds, panels and text follow the dark palette of [Crystal Ameba](https://crystal-ameba.org/).

| No. | Study | Direction |
| --- | --- | --- |
| 01 | [Relay](http://127.0.0.1:3000/concepts/relay/) | A physical switch with one input and two outputs |
| 02 | [Orbit](http://127.0.0.1:3000/concepts/orbit/) | A centered headline surrounded by orbital paths |
| 03 | [Summit](http://127.0.0.1:3000/concepts/summit/) | An alpine trail guide with a panoramic print |
| 04 | [Metro](http://127.0.0.1:3000/concepts/metro/) | A transit map of the local and Docker routes |
| 05 | [Courier](http://127.0.0.1:3000/concepts/courier/) | An ink illustration of a hare delivering a task |
| 06 | [Bench](http://127.0.0.1:3000/concepts/bench/) | A terminal workspace with the build simulator in view |
| 07 | [Fold](http://127.0.0.1:3000/concepts/fold/) | A split layout with a folded paper plane |
| 08 | [Folio](http://127.0.0.1:3000/concepts/folio/) | A typeset manual with a geometric engraving |
| 09 | [Current](http://127.0.0.1:3000/concepts/current/) | A typographic poster with curved tracks |
| 10 | [Arcade](http://127.0.0.1:3000/concepts/arcade/) | A pixel adventure with two bridges |
| 11 | [Nocturne](http://127.0.0.1:3000/concepts/nocturne/) | Headlights tracing two routes through a city at night |
| 12 | [Blueprint](http://127.0.0.1:3000/concepts/blueprint/) | An exploded diagram of tasks, tools and commands |
| 13 | [Wool](http://127.0.0.1:3000/concepts/wool/) | A felt octopus holding a plug for each toolchain |
| 14 | [Gazette](http://127.0.0.1:3000/concepts/gazette/) | A newspaper front page with a woodcut and links to CLI examples |
| 15 | [Alloy](http://127.0.0.1:3000/concepts/alloy/) | A chrome letter R between two halves of a headline |
| 16 | [Desk](http://127.0.0.1:3000/concepts/desk/) | A retro desktop with shortcuts and a Rutofile window |
| 17 | [Ink](http://127.0.0.1:3000/concepts/ink/) | A Korean ink landscape and a red seal that reads 루토 |
| 18 | [Module](http://127.0.0.1:3000/concepts/module/) | A geometric grid with links to the guide and build simulator |
| 19 | [Scope](http://127.0.0.1:3000/concepts/scope/) | An oscilloscope trace that changes with the selected tools |
| 20 | [Harbor](http://127.0.0.1:3000/concepts/harbor/) | A miniature shipping port for the Docker build example |
| 21 | [Wool Pearl](http://127.0.0.1:3000/concepts/pearl/) | White felt and graphite cables against near-black |
| 22 | [Wool Ember](http://127.0.0.1:3000/concepts/ember/) | Orange felt and a matching icon on the same dark background |

Ember uses the production logo files above. The other studies keep their [symbols](content/concepts/logos/) and [horizontal logos](content/concepts/lockups/) in the draft section. All are standalone SVGs with the lettering converted to paths. Orbit, Bench, Arcade, Nocturne, Blueprint, Scope, Wool Pearl and Wool Ember use light lettering for dark backgrounds.

The studies share the navigation, search and route simulator. Their hero templates live in `templates/concepts/`. The three Wool studies share the Ember homepage template. Drafts under `content/concepts/` keep their own assets out of regular builds. To refresh a gallery thumbnail, capture the first 1440 × 900 px of the matching page in its default theme, then export it at 960 × 600 px as `content/concepts/thumbs/<design>.webp`.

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

The illustrations were generated for these previews. Geist, Geist Mono, Jersey 10, Charis SIL, Anton, Fraunces, Instrument Serif, UnifrakturCook, Fredoka, Space Grotesk and Archivo Black use the SIL Open Font License. Tabler Icons uses the MIT license. License files are included under `static/` and `content/concepts/fonts/`.
