<div align="center">
  <img src=".github/assets/readme-banner.png" width="960" alt="Ruto — an orange felt octopus holds two plugs above winding cables, beneath the Ruto logo">
  <p><strong>One task, many ways.</strong></p>
  <p>A small task runner that picks the first complete route for your machine.</p>
</div>

<p align="center">
  <a href="#development"><img src="https://img.shields.io/badge/CONTRIBUTIONS-WELCOME-000000?style=for-the-badge&labelColor=black" alt="Contributions welcome"></a>
  <a href="https://github.com/hahwul/ruto/releases"><img src="https://img.shields.io/github/v/release/hahwul/ruto?style=for-the-badge&color=black&labelColor=black&logo=web" alt="Latest Ruto release"></a>
  <a href="https://crystal-lang.org"><img src="https://img.shields.io/badge/Crystal-000000?style=for-the-badge&logo=crystal&logoColor=white" alt="Crystal"></a>
</p>

<p align="center">
  <a href="#installation">Installation</a> ·
  <a href="#quick-start">Quick start</a> ·
  <a href="https://ruto.hahwul.com/">Documentation</a> ·
  <a href="https://github.com/hahwul/ruto/releases">Releases</a>
</p>

Ruto (루토, *Run + Route*) is a small task runner written in Crystal. Give a task several implementations and keep the command the same on every machine. For example, `ruto build` can use a local compiler when the toolchain is complete and Docker when a prerequisite is missing.

## Installation

### Homebrew (macOS and Linux)

```sh
brew install hahwul/ruto/ruto
ruto --version
```

Without Homebrew, download a [standalone archive](https://ruto.hahwul.com/installation/#standalone-archives) for x86_64 or ARM64. Both options include the CLI, man page and shell completions.

### Linux packages

On Arch Linux, install [`ruto` from the AUR](https://aur.archlinux.org/packages/ruto) with `yay -S ruto` or `paru -S ruto`.

[GitHub Releases](https://github.com/hahwul/ruto/releases/latest) provides `.deb` (Debian or Ubuntu), `.rpm` (Fedora or RHEL) and `.apk` (Alpine) packages. Snap users can download the `.snap` file only from GitHub Releases. Get `SHA256SUMS` from the same release and [verify and install your package](https://ruto.hahwul.com/installation/#linux-packages).

### Nix

Copy [ruto.nix](packaging/nix/ruto.nix) next to your `shell.nix` for v0.1.0. It selects the matching Linux or Darwin archive on x86_64 or aarch64 and verifies its SHA-256 hash. For later releases, use the `ruto.nix` attached to the release.

```nix
{ pkgs ? import <nixpkgs> {} }:
pkgs.mkShellNoCC {
  packages = [ (pkgs.callPackage ./ruto.nix {}) ];
}
```

Run `nix-shell --pure --run 'ruto --version'` to verify the installation.

### Windows (experimental)

On x86_64 Windows, install with [Chocolatey](https://community.chocolatey.org/packages/ruto) from an elevated PowerShell window.

```powershell
choco install ruto
```

You can also [download and verify](https://ruto.hahwul.com/installation/#windows) `ruto-v*-windows-x86_64.exe`, rename it to `ruto.exe` and put it on your `PATH`. Tasks need Git for Windows or another `sh.exe` on your `PATH`.

### Docker

To lint a project with the [Linux amd64 or arm64 image](https://github.com/hahwul/ruto/pkgs/container/ruto), run this from the directory containing its Rutofile.

```sh
docker run --rm -v "$PWD:/work:ro" ghcr.io/hahwul/ruto:latest --lint
```

Ruto discovers tools inside the container. See the [Docker guide](https://ruto.hahwul.com/installation/#docker) for version tags and local builds.

### GitHub Actions

Use the [setup action](action.yml) to install a specific release on Linux or macOS (x86_64 or ARM64). It checks the native archive against the release's `SHA256SUMS` and puts `ruto` on `PATH` for the remaining steps.

```yaml
steps:
  - uses: actions/checkout@v6
  - uses: hahwul/ruto@dbd4164a4115e47d2eaa9c6c9abf5189a7840756
    with:
      version: '0.1.0'
  - run: ruto --version
  - run: ruto --lint
```

The commit SHA pins the installer. The required `version` input pins the CLI separately and accepts `0.1.0` or `v0.1.0`.

### From source

On macOS or Linux with [Crystal](https://crystal-lang.org/install/) 1.22.3 or newer and Shards, build and install Ruto under `$HOME/.local`.

```sh
git clone https://github.com/hahwul/ruto.git
cd ruto
scripts/install.sh
export PATH="$HOME/.local/bin:$PATH"
ruto --version
```

Add the `export` line to your shell profile to keep Ruto on your `PATH`.

For a local build, run `shards build --release` to create `bin/ruto`. To use it in the examples below, run `export PATH="$PWD/bin:$PATH"` from the checkout before changing directories. This applies only to the current shell.

The [installation guide](https://ruto.hahwul.com/installation/) covers custom prefixes and project-local Shards installs. To build release packages, see [packaging](packaging/README.md).

## Quick start

In an empty project directory, create and run your first task.

```sh
ruto --init
ruto hello
```

The first command creates a two-line `Rutofile`. The second prints `Hello, Ruto!`.

```text
hello:
    echo 'Hello, Ruto!'
```

Run `ruto` to list tasks and their descriptions. From a subdirectory, the same commands find the nearest project.

`ruto --init` respects your umask on macOS and Linux and refuses to create a second file if any spelling of `Rutofile` already exists in the current directory.

## One name, two builds

From the root of a Ruto checkout, try the same build on two simulated machines. Neither preview needs Crystal, Shards or Docker installed.

```sh
ruto -f examples/hello/Rutofile --why build --tools crystal,shards,docker
ruto -f examples/hello/Rutofile --why build --tools crystal,docker
```

The first preview shows **`build [crystal]`**. The second leaves Shards out of the simulated tool list and shows **`build [docker]`**. Crystal is still present, but the local build needs `deps`, which requires Shards.

`-f` selects the [hello example](examples/hello/Rutofile). `--tools` sets the exact list of available executables for each preview. `--why` explains the choice without running any task or check.

The [hello project](examples/hello/) includes this [Rutofile](examples/hello/Rutofile), a small Crystal app, a spec, a Compose service, and a local release script.

```text
fmt [crystal]:
    crystal tool format

deps [shards]:
    ? shards check
    shards install

build [crystal]: deps
    crystal build src/app.cr -o app

build [docker]:
    docker compose run --rm build

test [crystal]: deps
    crystal spec

release: build test
    ./scripts/release.sh
```

Try the local route from the repository root with Crystal and Shards installed.

```sh
cd examples/hello
ruto --dry-run build
ruto release
./dist/hello
```

`release` builds the app, runs the tests, and copies the binary to `dist/hello`. It requires local Crystal and Shards because `test` has only a local implementation. It publishes nothing.

For `ruto build`, Ruto considers the following tools on PATH.

| Available executables | Selected route |
| --- | --- |
| `crystal`, `shards`, `docker` | `deps`, then local build |
| `crystal`, `shards` | `deps`, then local build |
| `crystal`, `docker` | Docker build because `deps` needs `shards` |
| `docker` | Docker build |
| None | Exit 2 with the reasons for each rejected candidate |

The Docker route requires a running Docker engine, Compose, and the `build` service in [compose.yaml](examples/hello/compose.yaml). Docker may pull the Crystal image on first use. The container writes a Linux binary to `app`. The condition `[docker]` checks only the executable on PATH.

### Inspect or choose a route

Try these commands from the repository root. They read the example without executing any checks or body commands.

```sh
ruto -f examples/hello/Rutofile --doctor
ruto -f examples/hello/Rutofile --why build --tools crystal,docker
ruto -f examples/hello/Rutofile --show build
ruto -f examples/hello/Rutofile --dry-run --using docker build
```

- `--doctor` lists the declared tools and each task's availability. For blocked tasks it shows one cause for each of the first two routes, such as `missing tool 'shards'` or `blocked by 'deps'`. Use `--doctor build` for the full explanation and available routes. Follow-up inspection commands keep the selected file and simulated tools. Neither command runs the tools, contacts services, or installs anything.
- `--why build` explains the selected route, the candidates rejected before it, and the prerequisites that influenced the decision. It follows normal declaration order and stops at the first complete route. Use `--using TOOL` to explain a pinned choice. An unavailable plan exits 2.
- `--show build` shows **every** implementation, including alternatives after the winner. It marks the automatic choice, explains blocked candidates, and displays source locations, prerequisites, checks, and commands. When several candidates share a broken dependency, `--show` and `--doctor build` report the full error once and point later candidates to the first diagnosis.
- `--using docker build` limits selection to `build [docker]`. Remove `--dry-run` to execute that route. If Docker is missing or its prerequisites cannot run, the command exits 2. When several declarations use the same tool, the first complete one wins.

For multiple targets, `--using` applies to every name on the command line. Dependencies keep their usual automatic selection unless also named on the command line. When a blocked target has alternatives excluded by `--using`, Ruto suggests a `--dry-run` for all requested targets with automatic selection. The suggestion omits arguments after `--`.

An unguarded declaration never matches `--using`. A candidate requiring several tools must still satisfy all its conditions. Use a single executable name with `--using`. Ruto rejects conflicting `--using` or `--file` values before running tasks.

### Simulate another toolchain

From the hello project, try the following commands even if Docker is absent.

```sh
ruto --dry-run --tools crystal,docker build
ruto --dry-run --without shards build
ruto --tree --tools crystal,shards release
ruto --tree --all --tools crystal,docker build
```

`--tools` replaces PATH lookups with an exact set of available tools. The first command chooses Docker because Shards is absent. Use `--tools ''` to model an empty toolchain. `--without` removes tools from the current PATH for planning, so the second command needs Docker on the actual machine to find a route. Both options accept comma-separated names. You can repeat `--without`. Tab completion skips tools already excluded on the command line.

The flags `--tools` and `--without` are limited to `--dry-run`, `--why`, `--tree`, `--graph`, `--show`, and `--doctor`. OS and file conditions still use the real project. Checks remain unknown and no command runs.

The third command shows the local route. Shared prerequisites appear once in the execution plan.

```text
Simulated tools: crystal, shards
release
├── build [crystal]
│   └── deps [shards]
└── test [crystal]
    └── deps [shards] (shared)
```

`--tree --all` expands every candidate reachable from the requested task. A check mark means the candidate can run. Only candidates in the actual plan carry `(selected)`. A prerequisite on a rejected branch may be available without being selected.

The full tree checks all reachable branches for undefined dependencies and potential cycles, even behind unavailable tools. It reports these errors before printing the tree. Plain `--tree` follows the chosen route and accepts `--using`.

For a shorter explanation, run `ruto --why build --tools crystal,docker` in `examples/hello`. Crystal is present, but its prerequisite needs Shards.

```text
ruto │ Selected  build [docker]
       Simulated tools: crystal, docker

  ✗ build [crystal] (Rutofile:8)
    requires deps
    ↳ deps [shards] (Rutofile:4)
      'shards' missing from simulated tools

  ✓ build [docker] (Rutofile:11)
    found docker (simulated)
```

### Export a dependency graph

From `examples/hello`, save a diagram for a pull request or a CI artifact.

```sh
ruto --graph release --tools crystal,shards --format mermaid > release.mmd
ruto --graph release --tools crystal,shards --format dot > release.dot
ruto --graph release --tools crystal,shards,docker --all --format html > release.html
```

Arrows point to prerequisites. In the first two diagrams, `build` and `test` both point to a single `deps` node. Open the HTML file offline to see the available Docker alternative alongside the selected Crystal build.

Mermaid is the default. Like `--tree`, `--graph` accepts `--using` for the selected plan or `--all` for every reachable candidate. Diagrams include task names, conditions and declaration numbers. They omit commands, state checks and argument values.

### Tell builds apart when they use the same tool

In the [repository's Rutofile](Rutofile), both builds require Crystal. The first also depends on a task that needs Shards. Run these commands from the repository root to compare the summaries.

| Command | First line of `--why` |
| --- | --- |
| `ruto --why build --tools crystal,shards` | `ruto │ Selected  build [crystal] #1` |
| `ruto --why build --tools crystal` | `ruto │ Selected  build [crystal] #2` |

When candidates share the same conditions, `--why` shows the candidate number from `--show` on the first line and the comment above the declaration on the next line. Give each implementation a short, distinct comment. Without one, the summary shows the file and line number.

### Simulate routes in a browser

```sh
ruto -f examples/hello/Rutofile --web build
```

Open the printed loopback URL on the same machine. Start with all three tools checked. Clear `shards` and expand `build [crystal]` to see why its `deps [shards]` prerequisite fails. Docker takes over. Clear `docker` to see both routes blocked, then check `shards` to restore the local build. You can try every combination without installing any tools.

Switch targets or reset to the tools detected at startup. Each change also gives you a matching `--tree --all --tools` command to run from your original directory. OS and project files stay real. The simulator runs no tasks or checks and loads no external assets. Press Ctrl+C to stop it.

## Rutofile syntax

```text
task_name [condition1, condition2]: dependency1 dependency2
    ? check_command
    shell_command
    another_shell_command
```

- Save `Rutofile` as UTF-8 with LF or CRLF line endings. A leading byte order mark is optional.
- Start each header at the left margin. Only the name and colon are required in a header.
- Task and executable names start with an ASCII letter, digit, or underscore. They may also contain `.`, `+`, and `-` after the first character.
- Brackets are optional. All comma-separated conditions inside them must match. Bare executable names require an executable file on PATH. Shell builtins, aliases, and command arguments do not count.
- Use at most one OS condition from `os:linux`, `os:macos`, and `os:windows`. A `file:PATH` condition checks for a regular file relative to the project directory **before any task runs**. To check an artifact created by a prerequisite, use a `?` check after that prerequisite. Paths accept ASCII letters, digits, underscores, dots, plus signs, hyphens, and directory separators.
- Put zero or more task names after the colon, separated by whitespace. Include at least one body command unless the task only groups dependencies, as in `check: build test`.
- Use the same indentation for a task's check and all its commands. Choose spaces or tabs within that body. Mixed or inconsistent indentation and misplaced headers are errors. Ruto removes the indentation and the optional check marker. It preserves quotes, shell operators, internal and trailing whitespace, and `#` inside commands.
- Consecutive `#` comments at the left margin immediately above a header describe the task. A blank line separates unrelated comments. Both `ruto` and `ruto --list` show the first available description for each name. `ruto --show` keeps descriptions separate by candidate.
- Blank lines and indented comment lines are ignored, except for a leading indented shebang such as `#!/usr/bin/env bash`. Move the body to a script and call it from the task to select an interpreter or share shell state. A header can end with a `#` comment. The shell interprets inline comments in commands.
- Each body line runs in a fresh `/bin/sh -c`. Ruto rejects here-documents and unquoted, unescaped backslashes at the end of a command or check. Use one line or an external script for long commands. Put commands that share shell state on one line, for example `cd src && pwd`.

For example, the first route needs two tools and a project file.

```text
build [crystal, shards, file:shard.yml]:
    shards build

build [docker, file:compose.yaml]:
    docker compose run --rm build
```

The [Node.js](examples/node/Rutofile), [Python](examples/python/Rutofile) and [Go](examples/go/Rutofile) examples are templates to copy into an existing project. They demonstrate lockfile, OS, and container choices.

`ruto --fmt` normalizes header spacing, four-space indentation, check markers and LF line endings. It preserves comments and shell text, including trailing command whitespace. It validates syntax before writing. `ruto --fmt --check` leaves the file untouched and returns 2 when formatting is needed.

## Task aliases

Use `# @alias NAME` directly above a task to give it a shorter name. Repeat the annotation for more aliases.

```text
# @alias b
# @alias compile
# Build the app.
build [crystal]:
    crystal build src/app.cr "$@"

build [docker]:
    docker compose run --rm build "$@"

check: b
```

`ruto b -- --release` and `ruto compile -- --release` work just like `ruto build -- --release`. Each alias covers every implementation, so `ruto --using docker b` selects the Docker route. Dependencies can use aliases too. Running `ruto check build` builds the app once.

Aliases follow the same case-sensitive naming rules as tasks. Each alias must belong to one task and cannot be a task name. Repeating an alias for the same task is fine. The list shows `build (b, compile)`, and shell completion suggests all three names.

## Private tasks

Put `# @private` above any declaration to hide the task and all its aliases from listings, shell completion and the editor picker. Groups with only private tasks are hidden too. A leading underscore has no special meaning.

```text
run: _prepare
    echo ready

# @private
_prepare:
    echo preparing
```

Private tasks can still be run by name. Dependency trees, dry runs, lint and diagnostics include them.

## Task groups

Add `# @group NAME` to the comment block immediately above a task. Use one line per group. Other lines in the block describe the task.

```text
# @group Development
# Build the app.
build [crystal]:
    crystal build src/app.cr

build [docker]:
    docker compose run --rm build

# @group Development
# @group Quality checks
# Run the specs.
test [crystal]:
    crystal spec
```

Run `ruto` or `ruto --list` to see the groups.

```text
[Development]
  build  Build the app.
  test   Run the specs.

[Quality checks]
  test  Run the specs.
```

Use `ruto --groups` to list group names and `ruto --group "Quality checks"` to see one section. Names are case-sensitive and may contain spaces. A name must be nonempty, cannot start with `-` and cannot contain control characters.

Groups and tasks follow their first declaration. Ungrouped tasks appear first without a heading. When multiple declarations share a task name, Ruto combines their groups and lists the task once per group. Group membership never changes route selection or execution. A file without groups keeps its flat list.

## State checks

An optional `?` command on the first non-comment body line checks whether the task is already satisfied. Follow it with at least one body command.

```text
deps [shards]:
    ? shards check
    shards install
```

Before executing the plan, Ruto asks the target shell to parse each selected check and command separately with `-n`. A syntax failure reports the source line and stops the plan before any work begins. This includes commands a successful check might skip. Dry runs start no shells.

After the dependencies finish, Ruto runs `shards check` once. Exit 0 skips the body and reports `ruto │ Skipped   deps (check passed)`. Any other normal exit code runs `shards install`. If a signal kills the check shell, Ruto stops before the body. Checks are ordinary shell commands, so use a read-only check when possible.

## Dependency resolution

Ruto reads candidates in declaration order. It selects the first candidate whose condition and entire dependency chain are available. Only explicit bracketed conditions affect tool selection. Ruto never runs checks or body commands to decide which candidate to use.

Each plan looks up a given executable on PATH once, including missing tools. A new invocation checks again. A tool installed by an earlier command in the same invocation cannot change the plan.

Ruto finishes the plan before starting a shell. By default, dependencies run left to right, each after its own prerequisites, at most once per task name per invocation. In the example, the local `release` order is `deps`, `build`, `test`, `release`. The two references to `deps` share one check.

`ruto fmt test build` plans **all three tasks** before starting `fmt`. By default, targets run in the requested order, respecting dependencies. Repeated names and shared prerequisites run once, at the first point where they are needed. If `build` has no usable route, even `fmt` stays untouched.

A syntax error anywhere in the file stops parsing. An undefined task or a cycle encountered while planning stops execution before the first command. Cycle errors show the path, such as `build -> deps -> build`.

**Fallback ends when execution starts.** If the local compiler exits 17, Ruto returns 17. It never retries the build in Docker.

### Running independent tasks in parallel

Use `ruto -j 2 check` or `ruto --jobs 2 check` to run up to two ready tasks at a time. The default and `-j 1` keep the sequential order.

```text
deps:
    echo prepare

build: deps
    echo build

lint: deps
    echo lint

test: build
    echo test

check: lint test
```

Ruto runs `deps` once, then `lint` and `build` can overlap. As soon as `build` succeeds, `test` can start while `lint` is still running. Both branches must succeed before `check` finishes. Each task takes one slot for its check and all its commands. A passing check satisfies dependents immediately.

**Declare dependencies for tasks that write the same files or need a particular order.** Independent targets on the command line can also overlap. Ruto validates the whole plan and checks shell syntax before starting any work. On the first failure it stops starting tasks, waits for already running tasks to finish and returns the first failure status.

Parallel runs prefix each line on stdout and stderr with `[task]`, even with `-q`. Ruto adds a newline to unfinished lines and splits long lines into 64 KiB chunks. Use `-j 1` for raw output or interactive commands. Parallel jobs share redirected stdin. On Linux and macOS they receive EOF for terminal input. Redirect the output of background processes if they should outlive the task. Ruto waits for both output pipes to close.

## Passing arguments

Use `--` to pass arguments to the **last named task**. By default, prerequisites receive no arguments. Reference them as quoted shell parameters in the Rutofile.

```text
# Run Crystal specs with optional filters.
test [crystal]:
    crystal spec "$@"
```

```sh
ruto test -- --verbose
ruto test -- --example "reads a file"
```

Ruto supplies each argument separately to the task's check and to every body line. `"$@"` preserves spaces, empty arguments and literal shell characters. Use `"$1"` for the first argument or `"$#"` for the count. Commands that do not reference the arguments stay unchanged. In `ruto fmt test -- --verbose`, only `test` receives `--verbose`, even if the plan reaches it first as a prerequisite.

### Forwarding arguments

Append `($@)` to a dependency to pass the caller's arguments to its check and every command.

```text
package: clean prepare($@)
    printf 'package %s\n' "$1"
clean:
    echo clean
prepare:
    printf 'prepare %s\n' "$1"
```

With `ruto package -- "sample one"`, `prepare` and `package` each receive one argument. `clean` receives none. Mark each edge that should forward arguments, including in nested prerequisites. The formatter preserves the marker and JSON reports the canonical names in `forwarded_dependencies` on candidates that use it.

Use a fixed argument to give a common invocation its own task name.

```text
# @args 1
# @arg 1 quick|full
check:
    printf 'mode=%s\n' "$1"

quick: check(quick)
```

Run `ruto --dry-run quick` to see `check` receive `quick`. To combine fixed arguments with the caller's arguments, use `test(quick,$@,--quiet)`. If the caller receives `"sample one"`, then `test` receives three arguments in order, `quick`, `sample one` and `--quiet`. With no caller arguments, only `quick` and `--quiet` remain.

Separate arguments with commas and omit spaces. Each literal can contain ASCII letters, digits and `_ . + / : = -`. You can use `$@` once per dependency. Ruto passes the values directly without evaluating shell expressions.

In JSON, candidates with fixed arguments include `dependency_arguments`. Its entries line up with `dependencies`. Each entry is a list of declared values, including any `$@` marker, or `null` for a bare dependency. Dry-run steps show the resolved values in `arguments`.

Shared tasks run once. If selected paths request different argument lists for the same task, planning fails before any check or command. As before, an ordinary reference to the last explicit target uses that target's arguments.

Ruto options and task names must be valid UTF-8. On Unix, execution passes the original bytes after `--` to the shell. A dry run also requires those arguments to be valid UTF-8 so it can print them as quoted text or JSON.

### Validating task arguments

Declare argument counts and optional value constraints above a task. Ruto checks every selected candidate before running any command or state check, including on a dry run. A failed validation exits with code 2 and prints usage. An unannotated candidate accepts any arguments.

```text
# Generate a report.
# @args 1..2
# @arg 1 debug|release
# @arg 2 /[0-9]+/
report: prepare
    printf '%s\n' "$@"

prepare:
    echo preparing
```

Run `ruto report -- debug` or `ruto report -- release 3`. A missing mode or an invalid shard index stops the plan before `prepare` runs.

Run `ruto` or `ruto --list` to see literal choices below the task description. Use the description to explain the task's purpose and let `@arg` supply the values.

```text
report   Generate a report.
         $1  <debug | release>
prepare
```

Angle brackets mark required arguments. Square brackets mark optional ones. Here `@args 1..2` makes `$1` required. The optional second argument uses a regular expression, so it has no list of choices. If routes differ in choices or whether a position is required, Ruto labels each line with its route condition.

- `# @args 1` requires exactly one argument. `0..2` allows up to two, `1..` requires at least one, and `0` forbids arguments. An empty string counts as one argument.
- `# @arg N` checks position `N` only when supplied. Use `@args` to make it required. Positions start at 1. Each rule accepts either choices separated by `|` (letters, digits, `_`, `.`, `+`, `-`) or a slash-delimited regular expression matching the entire UTF-8 value.
- Rules apply to the selected declaration, including when invoked by alias or as a prerequisite. Invalid input never selects a different route. After `--`, shell completion suggests the selected target's literal choices.

Use `--show report` to see usage without supplying arguments. JSON candidates and dry-run steps include `argument_spec` when declared, with `min`, nullable `max`, `constraints` keyed by position and `usage`.

### Paths from a subdirectory

Commands run in the directory containing the selected Rutofile. Ruto keeps path arguments literal. Each check and command receives `RUTO_INVOCATION_DIR`, the absolute directory where you ran Ruto. To read a file relative to that directory, change directories on the same shell line.

```text
read:
    cd "$RUTO_INVOCATION_DIR" && cat "$1"
```

For example, run `ruto read -- "my notes.txt"` from the folder containing the notes. When the working directory differs, `--dry-run` and `--verbose` show where commands start.

## Checking the whole file

`ruto --lint` checks every candidate independently of PATH. It reports undefined references, repeated prerequisites, potential cycles across alternatives, and candidates that automatic selection can never reach. For example, a previous unconditional candidate with no prerequisites always wins. Two candidates with the same condition can both be useful when the first one has extra prerequisites.

Lint exits 2 on a finding. Parsing stops at the first syntax error. Once parsing succeeds, lint collects graph issues across the file. A normal invocation resolves only the requested routes, so an invalid dependency in an unused alternative can surface in lint before it affects a build. Plain lint starts no shells. Use `ruto --lint --check-shell` in CI to parse checks and commands for every declaration, including unavailable alternatives, with the host shell. This stops at the first shell syntax failure and never executes task commands.

## Dry run

`ruto --dry-run build` uses the same plan as `ruto build` and starts no shells. It shows the candidates rejected before the winner, the reason for each selection, and the numbered execution order. A check stays `unknown` until a real run. With `-j 2`, the preview shows prerequisites and the job limit. Completion order can vary.

With Crystal and Shards in a PATH directory called `tools`, the example prints the following plan.

```text
ruto │ Dry run   (no commands executed)

1. deps [shards] (Rutofile:4)
   found tools/shards
   ? shards check (unknown, run body only if nonzero)
   $ shards install
2. build [crystal] (Rutofile:8)
   found tools/crystal
   dependencies available: deps
   $ crystal build src/app.cr -o app
```

With Crystal and Docker but no Shards, the same command explains the fallback.

```text
ruto │ Dry run   (no commands executed)

   rejected build [crystal] (Rutofile:8): requires deps
   rejected deps [shards] (Rutofile:4): 'shards' missing or not executable on PATH
1. build [docker] (Rutofile:11)
   found tools/docker
   $ docker compose run --rm build
```

If neither build can start because both executables are missing, Ruto exits 2.

```text
ruto │ Error     no runnable candidate for 'build':
  build [crystal] (Rutofile:8): 'crystal' missing or not executable on PATH
  build [docker] (Rutofile:11): 'docker' missing or not executable on PATH
Check PATH and executable permissions.
```

### Read the plan as JSON

From the hello project, compare the plan with and without Shards.

```sh
ruto --dry-run --json --tools crystal,shards,docker build
ruto --dry-run --json --tools crystal,docker build
```

Both commands write one JSON object to stdout. The first plan contains `deps` and `build`. The second contains just the Docker implementation of `build`. On a planning error Ruto leaves stdout empty, writes diagnostics to stderr and returns 2.

- `targets` preserves the requested task names. `steps` lists unique tasks in dependency order. For a parallel plan, `jobs` gives the limit and each step's `dependencies` field determines when it can start.
- `tools` and `without` contain the simulation inputs. An omitted option is `null`. An empty `tools` array simulates a machine without executables.
- Each step includes `name`, the candidate fields from `--list --json`, literal `arguments`, the nullable `forced_by` tool, and a readable `reason` and `rejected` list. `check_status` is `"unknown"` for a pending check or `null` for a task without a check.

The output includes literal commands and arguments. Keep private values out of shared logs.

### Read diagnostics as JSON

```sh
ruto --doctor --json
ruto --doctor build --json --tools crystal,docker
```

Both forms write one JSON object to stdout without running checks or including shell commands. The report contains these fields.

- `target` is the requested task or `null` for the whole project. `simulated` and `simulation` describe the active `tools` or `without` filter.
- `tasks` lists each task once with `name`, `status` (`available`, `unavailable` or `invalid`), a nullable `reason`, and the `selected` candidate or `null`. A selection includes `location`, `description`, `conditions` and `dependencies`.
- For a single task, `tasks[0].candidates` includes every declaration, even those after the winner. Each includes its own `status`, a boolean `selected` flag and an array of `blockers`.
- `tools` lists declared tools for a project or inspected tools for one task. Each entry has `name`, `available`, `excluded` and `path`. Missing, excluded and fully simulated tools have a `null` path.

Unavailable routes are diagnostic information and exit 0. An invalid dependency or cycle encountered during diagnosis returns the report and exits 2. Argument, input and unknown-target errors leave stdout empty and send the error to stderr.

On Unix, file names can contain bytes that JSON cannot represent as UTF-8. If a Rutofile location or executable path cannot be encoded, Ruto exits 2 before writing JSON. Use a relative path with `-f` for a project under such a directory, or adjust `PATH` for an executable.

### Check routes in CI

Swapping two valid declarations can change which build wins while `--lint` still passes. Test the expected steps in order. From the repository root after building Ruto, try these assertions with Bash and jq.

```bash
set -euo pipefail
file=examples/hello/Rutofile
bin/ruto -f "$file" --dry-run --json --tools crystal,shards,docker build |
  jq -e '[.steps[] | [.name, .conditions]] == [["deps", ["shards"]], ["build", ["crystal"]]]'
bin/ruto -f "$file" --dry-run --json --tools crystal,docker build |
  jq -e '[.steps[] | [.name, .conditions]] == [["build", ["docker"]]]'
bin/ruto -f "$file" --doctor build --json --tools '' |
  jq -e '.tasks[0].status == "unavailable"'
```

The first two checks fail if the chosen route or its prerequisites change. The last checks the status explicitly because `--doctor` exits 0 for a missing route.

Run `bin/ruto check-routes` to build the CLI and run the [route checks used in CI](scripts/check-routes.sh) locally. They cover all eight tool combinations for the hello build, its release prerequisites and Ruto's own two Crystal build routes. The script uses simulated tools and needs no Docker daemon.

## Watch files

Use `ruto --watch test -- --example "reads a file"` to run a test immediately and repeat it on saves. Without `--watch`, the same task runs once.

```text
# @watch src/**/*.cr spec/**/*.cr !src/generated/**
test [crystal]:
    crystal spec "$@"
```

Ruto always watches the selected Rutofile. By default it also watches non-hidden files under that file's directory, recursively. To avoid rerun loops, list only inputs or exclude generated files with a pattern such as `# @watch !dist/** !build.log`. Patterns from the selected tasks and their dependencies are combined. Exclusions win.

Ruto polls for file creation, modification, replacement, renaming and deletion. A burst of saves triggers one run. Changes during execution queue one follow-up. Each run reloads the Rutofile and selects routes again with the same targets, options and arguments. Failures leave the watcher running. Press Ctrl+C to stop it and cancel active work.

## Profile a run

`ruto --profile release` **executes** the plan and writes a timing summary to stderr. Use `ruto -q --profile release` to hide progress and keep the summary. Task stdout stays available for pipes.

```text
ruto │ Profile
  deps       12.00 ms  ▏  skipped
  build        4.82 s  ██████████████████
  test         1.37 s  █████
  release    80.00 ms  ▏
  Total        6.28 s
```

Times vary by machine. Each row measures the task's own check and commands. Shared prerequisites appear once. The longest task fills the bar. Total time covers execution, excluding parsing and planning. Parallel rows appear in completion order, so their times can add up to more than the total. Failed tasks carry a `failed` marker. Ruto preserves the exit code and omits tasks that never started.

## CLI

| Command | Action |
| --- | --- |
| `ruto`, `ruto -l`, `ruto --list` | List tasks, descriptions and argument choices by group in declaration order |
| `ruto --groups [--json]` | List group names, one per line or as a JSON array |
| `ruto --group NAME [--json]` | List tasks in one group without running them |
| `ruto --list --json` | Export names, aliases, descriptions, groups and ordered candidates |
| `ruto --init` | Create a two-line Rutofile in the current directory or at `-f FILE` |
| `ruto --fmt [--check]` | Format the project file or check its formatting |
| `ruto TASK...` | Run one or more tasks and their dependencies |
| `ruto -j N TASK...`, `ruto --jobs N TASK...` | Run up to N ready tasks at once (default 1) |
| `ruto test -- ARGS...` | Supply positional shell arguments to `test` |
| `ruto --dry-run TASK...` | Preview the full plan without executing it |
| `ruto --dry-run --json TASK...` | Export the selected steps, choices and rejection reasons |
| `ruto --dry-run --tools TOOLS TASK` | Plan with exactly these executable names |
| `ruto --dry-run --without TOOLS TASK` | Plan as if these tools were missing |
| `ruto --why TASK` | Explain why this route won without running commands |
| `ruto --web [TASK]` | Explore routes in a read-only local simulator |
| `ruto --tree [--all] TASK` | View the chosen tree or all alternatives |
| `ruto --graph [--all] TASK [--format FORMAT]` | Export Mermaid, Graphviz DOT or standalone HTML |
| `ruto --using TOOL TASK...` | Require TOOL among each target's conditions |
| `ruto -q TASK`, `ruto --quiet TASK` | Suppress progress while retaining task output and failures |
| `ruto --verbose TASK` | Trace choices, checks, commands, per-task and total execution times |
| `ruto --watch TASK...` | Run now and repeat on input or Rutofile changes |
| `ruto --profile TASK...` | Execute the plan and summarize timings on stderr |
| `ruto --show TASK` | Inspect all candidates and the automatic choice |
| `ruto --doctor [TASK]` | Report tool paths and readiness or diagnose one task |
| `ruto --doctor [TASK] --json` | Export tool and task diagnostics as one JSON object |
| `ruto --lint` | Check the whole Rutofile independently of installed tools |
| `ruto -f FILE`, `ruto --file FILE` | Select a file for listing, inspection, planning or execution |
| `ruto --completions SHELL` | Print a Bash, Zsh or Fish completion script |
| `ruto -h`, `ruto --help` | Show usage |
| `ruto -v`, `ruto --version` | Print the installed version |

### Finding a Rutofile

Ruto looks in the current directory and then its parents. It matches the entire name `Rutofile` regardless of case. A nearby `rutofile` or `RuToFiLe` takes priority over a parent's `Rutofile`. Files such as `rutofile.yml`, `Rutofile.yaml` and `.rutofile` are ignored.

If a directory contains several spellings, the exact name `Rutofile` wins. Without that exact name, Ruto asks you to choose with `-f FILE`. A directory or broken symlink in place of the selected file stops the search.

Use `-f FILE` to bypass discovery and read a relative or absolute path. The file must use Ruto syntax regardless of its extension. Commands and relative PATH entries use the directory containing the chosen file. Help, version, and completion script generation work without a project.

By default, task processes inherit stdin, stdout, and stderr. Ruto writes progress and errors to stderr so task output can be piped. It suggests close matches for misspelled tasks, conditions, and options.

For example, `ruto build` in `examples/hello` with dependencies already installed can print the following.

```text
ruto │ Checking  deps [shards]
I: Dependencies are satisfied

ruto │ Skipped   deps (check passed)
ruto │ Running   build [crystal]

ruto │ Finished  build in 741.32 ms
```

Ruto marks progress with `ruto │` and leaves sequential command output unchanged. After a shell runs, Ruto starts its next message on a fresh line. This can add a blank line when the command already ended with a newline. By default, `Finished` shows the requested tasks and total execution time when the plan has multiple steps or takes at least one second. A short, single-step run omits that line.

Use `--verbose` to see declaration locations, route choices, check exit codes and timings even for short tasks. With `--profile`, the timing table includes the total instead. If a command fails, Ruto reports the task, exit code and command location even with `--quiet`.

`--list --json` returns an array in declaration order with one entry per task name. Each entry has `name`, nullable `description`, and arrays for `aliases`, `groups` and `candidates`. Filtering with `--group NAME` keeps all aliases, groups and candidates of each matching task. Each candidate includes `location`, `description`, `conditions`, `dependencies`, nullable `check`, and `commands`. This output is independent of tool availability and never contains Ruto's ANSI formatting. It includes the literal command text, as does verbose mode.

Ruto automatically colors task names and status messages on compatible terminals. It checks stdout and stderr separately, so redirected output stays plain even when diagnostics use color. Set `NO_COLOR=1` to disable colors, for example `NO_COLOR=1 ruto --list`. Ruto also disables colors when `TERM=dumb`. Shell completion scripts and suggestions always use plain text. Task commands control their own output.

Success returns 0. Ruto returns 2 for invalid arguments, file or syntax errors, undefined tasks, cycles, lint findings, and unavailable execution plans. `--doctor` and `--show` treat missing tools as information and return 2 for invalid definitions they encounter. A failing body command returns its own exit code, including 2 if that was its status. The diagnostic identifies the command's source line. Only run Rutofiles you trust.

On macOS and Linux, Ruto forwards `SIGINT`, `SIGTERM`, and `SIGHUP` and waits for all active shells to finish. In parallel mode or with all three standard streams redirected, Ruto gives each command or check its own process group. Sending a signal to Ruto also reaches the pipeline in that group. In sequential mode with a terminal attached, the shell stays in the terminal's foreground group for input and Ctrl+C. A signal sent directly to Ruto in this mode is forwarded to the shell.

Cancellation stops the plan even if the shell handles the signal and exits successfully. Signal exits use 128 plus the signal number, for example 130 for `SIGINT`. Scripts remain responsible for detached jobs and processes that ignore the signal.

### Shell completions

With `ruto` on PATH, run the line for your shell or add it to your shell's startup file. For Zsh, load the script after `compinit`.

```bash
# Bash
eval "$(ruto --completions bash)"
```

```zsh
# Zsh
autoload -Uz compinit && compinit
source <(ruto --completions zsh)
```

```fish
# Fish
ruto --completions fish | source
```

Completion reads the current project's names and conditions on demand. Try typing `ruto --using ` followed by Tab. After choosing a tool, Tab suggests only targets that declare it. With targets first, `ruto build test --using ` offers tools declared by both tasks. Simulation options still offer tools used by prerequisites. Zsh and Fish display descriptions alongside matches. Bash prints descriptions when listing multiple matches. Only the task name is inserted. Completion honors `-f` and never executes tasks.

### Editors

- **[VS Code](editors/vscode/)** highlights any capitalization of `Rutofile` and files ending in `.ruto`. It also offers **Ruto: Run Task** and **Ruto: Preview Task** in trusted workspaces. With Node and `vsce` available, run `bin/ruto vsix` and install `bin/ruto.vsix` via **Extensions: Install from VSIX**.
- **[Tree-sitter](editors/tree-sitter-ruto/)** includes highlight and Bash injection queries. Run `bin/ruto grammar` with the Tree-sitter CLI installed to check the grammar and highlighting.

## Why Ruto?

Like Just and Rake, Ruto gives a project a short vocabulary of named tasks. Its distinguishing feature is that repeated names form an ordered list of alternatives. You can add a container build next to the local one and keep using `ruto build`. The decision accounts for tools required by other tasks, so no shell script has to repeat that logic.

## Development

Contributions are welcome. Open an [issue](https://github.com/hahwul/ruto/issues) to report a bug or send a pull request describing the change and how you tested it.

From a checkout, run the local checks with the standard Crystal tools.

```sh
crystal tool format --check
shards build
crystal spec
```

Once built, `bin/ruto check` runs these checks through the project's own [Rutofile](Rutofile) and validates every bundled Rutofile. Use `bin/ruto fmt` to format Crystal code, `bin/ruto --fmt` to format the Rutofile itself, or `bin/ruto test -- spec/parser_spec.cr` to run one spec file. The CLI specs compile a fresh binary and use temporary projects with isolated PATH entries and fake tools. They exercise the installed completion shells and require no Docker daemon or network access.

In this checkout the `test` task runs from your directory if its first argument starts with `./` or `../`. For example, from `spec/` run `../bin/ruto test -- ./parser_spec.cr`. Use `bin/ruto docs` from the root to build the site locally with Hwaro.

### Release versions

Run `bin/ruto vc` (`version-check`) to compare the version in `shard.yml` with the CLI, its version spec and the Snap manifest. This check also runs in `bin/ruto check` and CI.

Run `bin/ruto vu` (`version-update`) to enter a new `X.Y.Z` version. Press Enter to leave the files unchanged, or pass the version directly with `bin/ruto vu -- 0.2.0`. The task edits local files only. Rebuild with `shards build` to update `bin/ruto --version`.

### Local benchmarks

Run `bin/ruto bench` to check the project, build the release binary and time it. Use `bin/ruto bench -- --rss` to include peak memory. To compare existing binaries on the same machine without rebuilding, run the following command for each one.

```sh
crystal run bench/cli.cr -- --rss /path/to/ruto
```

The [benchmark](bench/cli.cr) creates temporary projects, checks exit codes, and reports median wall time over nine runs after one warm-up. Measurements include process startup and exclude fixture generation. Output goes to the null device. The optional `--rss` flag measures peak resident memory in a separate run per case using `/usr/bin/time` on macOS or GNU time on Linux.

Cases cover task and tool completion, grouped listings, formatting checks, previews and inspection of long command bodies. They also exercise similar candidates, shared blockers and cycles, deep and wide dependency graphs, route explanations, profiling, tool diagnostics and execution of 100 separate shell lines.

## License

[MIT](LICENSE)
