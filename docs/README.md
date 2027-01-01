# Ruto documentation

Run `hwaro serve` from this directory and open [Ruto](http://127.0.0.1:3000/). The home page and reading pages share the Junction palette and theme preference.

The alternative landing pages are drafts. Use `hwaro serve --drafts` and open [the comparison view](http://127.0.0.1:3000/compare/) to revisit them.

| Concept | Path | Focus |
| --- | --- | --- |
| A · Junction | `/` | A highlighted road through a highway interchange and an interactive route example |
| B · Signal | `/signal/` | A pixel-art landscape and a terminal-style build preview |
| C · Switch | `/switch/` | A documentation sidebar and runnable examples in four languages |

## Logo and homepage studies

Run `hwaro serve --drafts` and open [Design studies](http://127.0.0.1:3000/concepts/). The gallery opens with designs 11–20. Choose **01–10** to revisit the first set or **All designs** to compare all twenty. Select a website or logo, then use the toolbar to switch between full width, a 390 px phone and the matching logo. The address bar tracks the selection. For example, [Metro on mobile](http://127.0.0.1:3000/concepts/#metro-mobile) and [Metro's logo](http://127.0.0.1:3000/concepts/#metro-logo) open the same study in different views.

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

Each study has a [symbol](content/concepts/logos/) and a [horizontal logo](content/concepts/lockups/) with the lettering converted to paths. Both are standalone SVGs. Orbit, Bench, Arcade, Nocturne, Blueprint and Scope use light lettering for dark backgrounds.

The studies share the navigation, search and route simulator. Their hero templates live in `templates/concepts/`. The draft section in `content/concepts/` keeps its assets out of regular builds. To refresh a gallery thumbnail, capture the first 1440 × 900 px of the matching page in its default theme, then export it at 960 × 600 px as `content/concepts/thumbs/<design>.webp`.

## Working on the site

Run `hwaro build` for a local build in `public/`. Use `--base-url` to preview a different origin or path. There is no JavaScript build step. The site serves its fonts, icons and illustrations locally.

The simulator in `templates/partials/demo.html` displays captured Ruto output. If you edit its Rutofile, save the displayed snippet as `Rutofile` in a temporary directory and refresh `static/build-plans.json` using `ruto --dry-run --tools crystal,shards,docker build` for each subset. Use `--tools ''` for the empty set. The page never executes a shell.

The illustrations were generated for these previews. Geist, Geist Mono, Jersey 10, Charis SIL, Anton, Fraunces, Instrument Serif, UnifrakturCook, Fredoka, Space Grotesk and Archivo Black use the SIL Open Font License. Tabler Icons uses the MIT license. License files are included under `static/` and `content/concepts/fonts/`.
