# Ruto 0.1.0 product review

**Recommendation for the next release** — Help teams prove which implementation
of a task each environment will select. Start with accurate examples, a short
demo and a CI recipe using the existing CLI.

Ruto is a good fit when some teammates build locally and others use containers.
It can explain why an installed compiler was passed over by tracing a missing
tool to a prerequisite. A project with one way to run each task has less reason
to replace its existing scripts.

## What worked

From a built checkout, run both commands without installing Docker.

```sh
bin/ruto -f examples/hello/Rutofile --why build --tools crystal,shards,docker
bin/ruto -f examples/hello/Rutofile --why build --tools crystal,docker
```

The first plan uses Crystal. The second still has Crystal, but `deps` needs
Shards, so Docker wins. The explanation includes the rejected prerequisite and
its source line. The same fallback cannot rescue `release` because `test` also
requires `deps`.

I checked all eight subsets of the three tools in the [hello example](examples/hello/Rutofile).
Each row groups environments that produced the same plan.

| Tools available | Build plan | Release plan |
| --- | --- | --- |
| Crystal + Shards, with or without Docker | `deps → build [crystal]` | `deps → build → test → release` |
| Docker alone, Docker + Crystal, Docker + Shards | `build [docker]` | Unavailable |
| None, Crystal alone, Shards alone | Unavailable | Unavailable |

For all eight builds, `--doctor`, `--dry-run` and execution against isolated
stub executables agreed on the route or refusal. The actual local `release`
also passed and its binary printed `Hello, Ruto!`.

Keep three [execution guarantees](spec/ruto_spec.cr). Plan every target before
starting a shell, run shared prerequisites once and propagate a failing body
command's exit code. Retrying a failed build on another route could repeat side effects.

## What to improve first

### 1. Make the example match the availability report

In a copy of the hello project, `--doctor fmt` reported `available` in all eight
environments. In the four without Crystal, `fmt` then failed in the shell with
exit 127. The header is unguarded. Ruto checks declared conditions and leaves
shell commands opaque.

Changing just `fmt:` to `fmt [crystal]:` in the copy turned all four failures
into planning refusals (exit 2) and preserved the four working cases. Apply
that change to the example and [README](README.md#one-name-two-builds) together.
Add a regression check for `--doctor fmt --tools ''` and the corresponding dry
run. Keep the same distinction explicit for Docker. Finding its executable
does not establish that Compose and the daemon work.

### 2. Put the two-route demo next to installation

The [quick start](README.md#quick-start) and `--init` teach a single shell task.
The [guide](docs/content/guide.md) already adds a second route later. Put the two
`--why` commands above immediately after building from source. Keep the starter
file small. Once a release archive is verified, lead with a binary install for
teammates who lack Crystal. The [packaging workflow](.github/workflows/package.yml)
exists and the remote had no version tags at review time.

**Proposed usability test** — Give five new users a clean environment and the
guide. Aim for at least four to explain the missing Shards dependency and
preview the Docker choice unaided within two minutes of installing Ruto.
Record installation problems separately.

### 3. Give maintainers a way to test route choices in CI

After I swapped the two `build` declarations in a copy, `--lint` and
`--fmt --check` still passed. The two previews above also succeeded, but
both picked Docker. A valid reorder can change project policy. Test the
expected choice explicitly.

Run this example from the repository root with Bash and jq. The first
assertion catches the reorder. The second protects the fallback. The third
checks the absence of a route.

```bash
set -euo pipefail
file=examples/hello/Rutofile

expect_build_plan() {
  bin/ruto -f "$file" --dry-run --json --tools "$1" build |
    jq -e --argjson expected "$2" '[.steps[] | [.name, .conditions]] == $expected'
}

expect_build_plan crystal,shards,docker '[["deps",["shards"]],["build",["crystal"]]]'
expect_build_plan crystal,docker '[["build",["docker"]]]'
bin/ruto -f "$file" --doctor build --json --tools '' |
  jq -e '.tasks[0].status == "unavailable"'
```

`--doctor` returns 0 for an unavailable task. Read its status field.
`--dry-run` returns 2 when planning fails and emits no JSON in that case.
Avoid matching line numbers or prose. Keep raw plans out of shared logs
because they include literal commands and arguments.

## Two experiments before extending the language

- **Distinguish routes with the same tool.** In the [root Rutofile](Rutofile),
  `bin/ruto --why build --tools crystal,shards` and
  `bin/ruto --why build --tools crystal` both say `build → crystal`. The first
  selects `shards build` and the second selects `crystal build` directly. The
  details distinguish them. Try giving each candidate a distinct description
  and showing it in the [summary](src/ruto/inspector.cr) when conditions match.
  Test whether readers can identify the chosen implementation from the first
  line alone. In CI, include the prerequisites in the assertion.
- **Find the limits of tool simulation.** Try the CI recipe in two downstream
  projects. For the [Node template](examples/node/Rutofile), I simulated both
  tools and varied the lockfiles in temporary directories. With neither file
  the plan failed. Each file alone selected its matching manager. With both
  files present, Ruto picked pnpm for both steps. Tool simulation uses real
  files and the host OS.
  If teams repeatedly need many fixture directories, prototype file simulation
  for inspection commands and compare its output with the real fixtures.

## Where to defer investment

Keep the existing [editor distribution work](https://github.com/hahwul/ruto/issues/1)
separate from route selection. Defer new scheduling features and more parser
optimization until real projects show a bottleneck. On this Linux host the
[release benchmark](bench/cli.cr) took 3.42 ms to preview a two-line task,
20.26 ms to preview 10,000 steps and 102.76 ms to execute 100 separate shell
lines. These are medians of nine runs after one warm-up, including startup.
Combining shell lines would change how state carries between commands.

## Review scope

Tested [`52beff8`](https://github.com/hahwul/ruto/commit/52beff80af2162409e4b4bb03b931bd1fa43d014)
on Linux x86-64 with Crystal 1.22.3. A staged source install, `--init` and
running the starter from a subdirectory worked. `bin/ruto check` passed 232
Crystal examples plus lint and formatting checks for all five Rutofiles.
All six VS Code extension tests passed. The Docker route used a stub. Other
operating systems and published packages remain untested in this review.
The product priorities are proposals pending feedback from users.
