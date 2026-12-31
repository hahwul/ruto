# Ruto

**One task, many ways.**

Ruto (루토, *Run + Route*) is a small task runner written in Crystal. Give a task several implementations and keep the command the same on every machine. For example, `ruto build` can use a local compiler when the toolchain is complete and Docker when a prerequisite is missing.

## Quick start

Save these two lines in a file named `Rutofile` in the current directory.

```text
hello:
    echo 'Hello, Ruto!'
```

Run `ruto hello` to print `Hello, Ruto!`. Run `ruto` to list tasks and their descriptions. No configuration header is needed. From a subdirectory, the same commands find the nearest project.

## Build and install

Build from a source checkout on macOS or Linux with Crystal 1.22.3 or newer and Shards. Ruto uses only the Crystal standard library.

```sh
shards build --release
bin/ruto --version
```

To install the binary for your user, run the following commands from the repository root. Add the last line to your shell profile to keep the directory on your PATH.

```sh
mkdir -p "$HOME/.local/bin"
install -m 755 bin/ruto "$HOME/.local/bin/ruto"
export PATH="$HOME/.local/bin:$PATH"
```

With just the compiler, use `mkdir -p bin && crystal build --release src/ruto.cr -o bin/ruto`. The resulting CLI runs tasks with `/bin/sh`. A project only needs the tools its tasks use.

## One name, two builds

The [hello project](examples/hello/) includes this [Rutofile](examples/hello/Rutofile), a small Crystal app, a spec, a Compose service, and a local release script.

```text
fmt:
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

Try the local route from the repository root after building Ruto.

```sh
cd examples/hello
../../bin/ruto --dry-run build
../../bin/ruto release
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
bin/ruto -f examples/hello/Rutofile --doctor
bin/ruto -f examples/hello/Rutofile --show build
bin/ruto -f examples/hello/Rutofile --dry-run --using docker build
```

- `--doctor` lists the declared tools, their paths or missing status, and each task's availability after resolving dependencies. It never runs the tools, contacts services, or installs anything.
- `--show build` shows **every** implementation, including alternatives after the winner. It marks the automatic choice, explains blocked candidates, and displays source locations, prerequisites, checks, and commands.
- `--using docker build` limits selection to `build [docker]`. Remove `--dry-run` to execute that route. If Docker is missing or its prerequisites cannot run, the command exits 2. When several declarations use the same tool, the first complete one wins.

For multiple targets, `--using` applies to every name on the command line. Dependencies keep their usual automatic selection unless also named on the command line. An unguarded declaration never matches `--using`.

## Rutofile syntax

```text
task_name [executable]: dependency1 dependency2
    ? check_command
    shell_command
    another_shell_command
```

- Save `Rutofile` as UTF-8 with LF or CRLF line endings. A leading byte order mark is optional.
- Start each header at the left margin. Only the name and colon are required in a header.
- Task and executable names start with an ASCII letter, digit, or underscore. They may also contain `.`, `+`, and `-` after the first character.
- Use at most one executable name in brackets. Ruto looks for an executable file on PATH. Shell builtins, aliases, paths, and command arguments cannot serve as conditions.
- Put zero or more task names after the colon, separated by whitespace. Include at least one body command unless the task only groups dependencies, as in `check: build test`.
- Use the same indentation for a task's check and all its commands. Choose spaces or tabs within that body. Mixed or inconsistent indentation and misplaced headers are errors. Ruto removes the indentation and the optional check marker. It preserves quotes, shell operators, internal and trailing whitespace, and `#` inside commands.
- Consecutive `#` comments at the left margin immediately above a header describe the task. A blank line separates unrelated comments. Both `ruto` and `ruto --list` show the first available description for each name. `ruto --show` keeps descriptions separate by candidate.
- Blank lines and indented comment lines are ignored. A header can end with a `#` comment. The shell interprets inline comments in commands.
- Each body line runs in a fresh `/bin/sh -c`. Put commands that share shell state on one line, for example `cd src && pwd`.

## State checks

An optional `?` command on the first non-comment body line checks whether the task is already satisfied. Follow it with at least one body command.

```text
deps [shards]:
    ? shards check
    shards install
```

After the dependencies finish, Ruto runs `shards check` once. Exit 0 skips the body and reports `skipping deps (check passed)`. Any other normal exit code runs `shards install`. If a signal kills the check shell, Ruto stops before the body. Checks are ordinary shell commands, so use a read-only check when possible.

## Dependency resolution

Ruto reads candidates in declaration order. It selects the first candidate whose condition and entire dependency chain are available. Only explicit bracketed conditions affect tool selection. Ruto never runs checks or body commands to decide which candidate to use.

Each plan looks up a given executable on PATH once, including missing tools. A new invocation checks again. A tool installed by an earlier command in the same invocation cannot change the plan.

Ruto finishes the plan before starting a shell. Dependencies run left to right, each after its own prerequisites, at most once per task name per invocation. In the example, the local `release` order is `deps`, `build`, `test`, `release`. The two references to `deps` share one check.

`ruto fmt test build` plans **all three tasks** before starting `fmt`. Targets run in the requested order, respecting dependencies. Repeated names and shared prerequisites run once, at the first point where they are needed. If `build` has no usable route, even `fmt` stays untouched.

A syntax error anywhere in the file stops parsing. An undefined task or a cycle encountered while planning stops execution before the first command. Cycle errors show the path, such as `build -> deps -> build`.

**Fallback ends when execution starts.** If the local compiler exits 17, Ruto immediately returns 17. It never retries the build in Docker.

## Passing arguments

Use `--` to pass arguments to the **last named task**. Reference them as quoted shell parameters in the Rutofile.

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

## Checking the whole file

`ruto --lint` checks every candidate independently of PATH. It reports undefined references, repeated prerequisites, potential cycles across alternatives, and candidates that automatic selection can never reach. For example, a previous unconditional candidate with no prerequisites always wins. Two candidates with the same condition can both be useful when the first one has extra prerequisites.

Lint exits 2 on a finding. Parsing stops at the first syntax error. Once parsing succeeds, lint collects graph issues across the file. A normal invocation resolves only the requested routes, so an invalid dependency in an unused alternative can surface in lint before it affects a build. Lint never evaluates shell code.

## Dry run

`ruto --dry-run build` uses the same plan as `ruto build` and starts no shells. It shows the candidates rejected before the winner, the reason for each selection, and the numbered execution order. A check stays `unknown` until a real run.

With Crystal and Shards in a PATH directory called `tools`, the example prints the following plan.

```text
Dry run (no commands executed)
1. deps [shards] (Rutofile:4) - found tools/shards
   ? shards check (unknown, run body only if nonzero)
   $ shards install
2. build [crystal] (Rutofile:8) - found tools/crystal, dependencies available: deps
   $ crystal build src/app.cr -o app
```

With Crystal and Docker but no Shards, the same command explains the fallback.

```text
Dry run (no commands executed)
   rejected build [crystal] (Rutofile:8): requires deps
   rejected deps [shards] (Rutofile:4): 'shards' missing or not executable on PATH
1. build [docker] (Rutofile:11) - found tools/docker
   $ docker compose run --rm build
```

If neither build can start because both executables are missing, Ruto exits 2.

```text
ruto: no runnable candidate for 'build':
  build [crystal] (Rutofile:8): 'crystal' missing or not executable on PATH
  build [docker] (Rutofile:11): 'docker' missing or not executable on PATH
Check PATH or add an alternative in Rutofile
```

## CLI

| Command | Action |
| --- | --- |
| `ruto`, `ruto -l`, `ruto --list` | List unique names in first-declaration order with descriptions when available |
| `ruto TASK...` | Run one or more tasks and their dependencies |
| `ruto test -- ARGS...` | Supply positional shell arguments to `test` |
| `ruto --dry-run TASK...` | Preview the full plan without executing it |
| `ruto --using TOOL TASK...` | Require an explicit `[TOOL]` condition on each target |
| `ruto --show TASK` | Inspect all candidates and the automatic choice |
| `ruto --doctor` | Report tool paths and task readiness |
| `ruto --lint` | Check the whole Rutofile independently of installed tools |
| `ruto -f FILE`, `ruto --file FILE` | Select a file for listing, inspection, planning or execution |
| `ruto --completions SHELL` | Print a Bash, Zsh or Fish completion script |
| `ruto -h`, `ruto --help` | Show usage |
| `ruto -v`, `ruto --version` | Print the installed version |

Ruto searches the current directory and then its parents, stopping at the closest `Rutofile`. It must be a regular file or a symlink to one. An invalid entry stops the search. `-f FILE` uses the supplied path relative to the caller's directory, or an absolute path, and disables discovery. Commands and relative PATH entries use the directory containing the chosen file. Help, version, and completion script generation work without a project.

Task processes inherit stdin, stdout, and stderr. Ruto writes progress and errors to stderr so task output can be piped. It suggests close matches for misspelled tasks, conditions, and options.

Ruto automatically colors task names and status messages on compatible terminals. It checks stdout and stderr separately, so redirected output stays plain even when diagnostics use color. Set `NO_COLOR=1` to disable colors, for example `NO_COLOR=1 ruto --list`. Ruto also disables colors when `TERM=dumb`. Shell completion scripts and suggestions always use plain text. Task commands control their own output.

Success returns 0. Ruto returns 2 for invalid arguments, file or syntax errors, undefined tasks, cycles, lint findings, and unavailable execution plans. `--doctor` and `--show` treat missing tools as information and return 2 for invalid definitions they encounter. A failing body command returns its own exit code, including 2 if that was its status. The diagnostic identifies the command's source line. Only run Rutofiles you trust.

During execution Ruto forwards `SIGINT`, `SIGTERM`, and `SIGHUP` to the active shell and waits for it to finish. Cancellation stops the plan, even if the shell handles the signal and exits successfully. Signal exits use 128 plus the signal number, for example 130 for `SIGINT`. Scripts that start their own background processes are responsible for their cleanup.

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

Completion reads the current project's names and conditions on demand. Try typing `ruto --using ` followed by Tab. After choosing a tool, Tab suggests only targets that declare it. Completion honors `-f` and never executes tasks.

## Why Ruto?

Like Just and Rake, Ruto gives a project a short vocabulary of named tasks. Its distinguishing feature is that repeated names form an ordered list of alternatives. You can add a container build next to the local one and keep using `ruto build`. The decision accounts for tools required by other tasks, so no shell script has to repeat that logic.

## Development

From a checkout, run the local checks with the standard Crystal tools.

```sh
crystal tool format --check
shards build
crystal spec
```

Once built, `bin/ruto check` runs these checks through the project's own [Rutofile](Rutofile) and lints both Rutofiles. Use `bin/ruto fmt` to format the code or `bin/ruto test -- spec/parser_spec.cr` to run one spec file. The CLI specs compile a fresh binary and use temporary projects with isolated PATH entries and fake tools. They exercise the installed completion shells and require no Docker daemon or network access.

### Local benchmarks

Run `bin/ruto bench` to check the project, build the release binary and time it. To compare existing binaries on the same machine, run `crystal run bench/cli.cr -- /path/to/ruto` for each one.

The [benchmark](bench/cli.cr) creates temporary projects, checks exit codes, and reports median wall time over nine runs after one warm-up. Each measurement includes process startup and excludes fixture generation. Output goes to the null device. The benchmark covers listing, previewing deep and wide dependency graphs, lint, tool and task diagnostics, missing tools, and executing 100 separate shell lines.

## License

[MIT](LICENSE)
