+++
toc = true
title = "CLI reference"
description = "List, inspect, simulate and run tasks from the terminal."
+++

Run `ruto` to list tasks. Run `ruto build test` to plan both tasks together. Arguments after `--` go to the last target. A task can [forward them to prerequisites](/rutofile/#shell-arguments) and [validate their count and values](/rutofile/#argument-validation).

You can use a [task alias](/rutofile/#task-aliases) anywhere you would type a task name. JSON reports keep the spelling you entered in `targets` (dry run) or `target` (doctor). Steps, dependencies and task records use the declared task name.

## Inspect a project

`ruto` and `ruto --list` show literal [argument choices](/rutofile/#argument-validation) below each task description. The position `$1` means the first argument after `--`. Angle brackets mark required arguments and square brackets mark optional ones.

```text
report  Generate a report.
        $1  <debug | release>
        $2  [json | text]
```

Run `ruto report -- debug` or `ruto report -- release json`. Shared choices appear once. If routes differ, the list labels their choices by condition. Use `ruto --show report` for argument counts and regular expressions.

- `ruto --groups` lists the group names in declaration order. Add `--json` for a JSON array.
- `ruto --group Development` shows one group. Quote names containing spaces. Press Tab after `--group ` to complete a name.
- `ruto --list --json` prints one entry per public task with its `aliases` and `groups` arrays and all candidates. Add `--group NAME` to filter by membership without running commands.
- `ruto --why build` explains the first runnable choice, earlier rejections and their dependencies. It stops at the winner and never starts a shell.
- `ruto --show build` shows all candidates and their commands.
- `ruto --doctor` lists tools and task availability. Blocked tasks show a cause for each of the first two routes, such as `missing tool 'shards'` or `blocked by 'deps'`.
- `ruto --doctor build` explains missing conditions and suggests available routes.
- `ruto --doctor --json` exports the project inventory. Add a task name to inspect every candidate for that task.
- `ruto --tree --all build` shows every reachable alternative. A check mark means available. Only the steps in the execution plan carry `(selected)`. This view also checks inactive branches for undefined tasks and cycles.

### Export a dependency graph

```sh
ruto --graph check --format mermaid > check.mmd
ruto --graph check --format dot > check.dot
ruto --graph check --all --format html > check.html
```

`--graph` writes Mermaid by default. Use `dot` for Graphviz or `html` for a standalone diagram you can open offline. Arrows point from a task to its prerequisites. Shared prerequisites appear once. The number after each label matches the candidate's declaration order in `--show`.

The default graph follows the selected plan. Pin a tool with `--using` or add `--all` to compare alternatives. In the full graph, `selected` marks the actual plan, `available` marks other runnable candidates and `blocked` includes the reasons a route cannot run. As with `--tree --all`, unavailable routes are informational, but undefined dependencies and cycles in any reachable branch fail the export.

Use `-f` to select a Rutofile and `--tools` or `--without` to simulate tools. Ruto never runs checks or commands during export. Only the diagram goes to stdout. It includes task names and conditions, including file paths, and omits shell code and argument values. Diagnostics go to stderr.

### Identify the selected implementation

When several candidates for a task have the same conditions in any order, `--why` includes the selected candidate's number and description. For example, both builds in Ruto's own Rutofile use Crystal. With only Crystal available, `ruto --why build --tools crystal` selects the second build.

```text
ruto │ Selected  build [crystal] #2
       Build bin/ruto directly with Crystal.
       Simulated tools: crystal

  ✗ build [crystal] (Rutofile:21)
    requires deps
    ↳ deps [shards] (Rutofile:13)
      'shards' missing from simulated tools

  ✓ build [crystal] (Rutofile:26)
    found crystal (simulated)
```

The number matches the declaration order in `--show`, even when you use an alias or pin a tool with `--using`. The description comes from the comment above the declaration. If there is no description, the summary shows the file and line number. You can also see these details for selected prerequisites.

## Preview a plan

```sh
ruto --why build --tools crystal,docker
ruto --why build --using docker
ruto --dry-run build
ruto --dry-run --json --tools crystal,docker build
ruto --dry-run --using docker build
ruto --tree --all --tools crystal,docker build
ruto --doctor --without shards build
```

`--tools` supplies an exact set of executables. `--without` hides named tools. Both work only with inspection commands. Neither changes your system. Dry runs leave state checks unknown. Follow-up inspection commands keep the same simulated environment.

Use `--dry-run --json` in scripts and editors. Read `steps` in dependency order, including each task's `conditions`, `dependencies`, `reason` and `rejected` alternatives. Each step's `arguments` array contains the resolved values. When present, `argument_spec` describes the count, constraints and usage. `forwarded_dependencies` lists the prerequisites that receive `$@`. Candidates with fixed arguments also include `dependency_arguments` in the same order as `dependencies`, with a list of declared values per entry and `null` for bare dependencies. A pending check has `check_status` set to `"unknown"`. A planning error leaves stdout empty and exits with code 2.

### Simulate routes in a browser

Run `ruto --web [TASK]` and open the printed URL on the same machine. The read-only server listens on `127.0.0.1` until you press Ctrl+C. With no task name, the simulator starts at the first declaration.

From a Ruto checkout, try `ruto -f examples/hello/Rutofile --web build`. Enable Crystal, Shards and Docker. Disable Shards and expand the blocked Crystal candidate to trace the failure to `deps [shards]` and its source line. Disable Docker too, then enable Shards to restore the local route.

Choose another target without losing your tool selection. Reset restores the executables detected on PATH at startup. The simulator reads the Rutofile once, checks files in its directory on each preview and uses the host OS. It never runs tasks or state checks. To reproduce the graph in a terminal, run the displayed `--tree --all` command from the directory where you started the server.

## Read diagnostic JSON

```sh
ruto --doctor --json
ruto --doctor build --json --tools crystal,docker
```

Each call writes one object to stdout. The `target` field is the requested name or `null`. The `simulated` flag and `simulation` object describe tool filters. Each entry in `tools` has a name, availability, an `excluded` flag and a nullable path.

Read `tasks` for each task's `status`, `reason` and `selected` declaration. For a single target, `tasks[0].candidates` lists every route with its own status, selection flag and `blockers` array. Diagnostic JSON omits shell commands.

An unavailable route is informational. Invalid dependencies and cycles encountered during diagnosis produce a report with exit code 2. An unknown target, unreadable file or syntax error leaves stdout empty.

## Check routes in CI

Reordering candidates can change which one wins even when `--lint` passes. In a CI job with Bash and jq, compare the ordered task names and conditions. This example runs from a Ruto checkout with `ruto` on PATH.

```bash
set -euo pipefail
file=examples/hello/Rutofile
ruto -f "$file" --dry-run --json --tools crystal,docker build |
  jq -e '[.steps[] | [.name, .conditions]] == [["build", ["docker"]]]'
ruto -f "$file" --doctor build --json --tools '' |
  jq -e '.tasks[0].status == "unavailable"'
```

The first check expects a single Docker step when Shards is missing. The second expects no route with an empty tool list. Check the status field because `--doctor` exits 0 for unavailable tasks.

Adapt the [full check script](https://github.com/hahwul/ruto/blob/main/scripts/check-routes.sh) to your project's tool combinations. Keep raw plans out of CI logs because they include literal commands and arguments.

## Run a task

Ruto marks its progress with `ruto │` on stderr. By default, task output goes directly to the terminal or pipe. A successful plan with multiple steps or at least one second of execution time ends with `Finished`, the requested tasks and the total time. Use `--verbose` to see timings for shorter runs too.

- `ruto --using docker build` restricts the requested task to a matching implementation. Pass one tool name. For multiple targets the restriction applies to every requested task, including those that also serve as dependencies.
- `ruto -f examples/hello/Rutofile build` reads a specific file.
- `ruto -q build` hides Ruto progress and keeps command output.
- `ruto --verbose build` prints choices, commands and timings.
- `ruto --profile build` runs the task and summarizes execution time on stderr. Add `-q` to hide progress while keeping the report.

Use `ruto test -- -v` to pass `-v` to the task. Without the separator, `-v` belongs to Ruto. When you start outside the project root, the text preview and verbose output show the working directory. Each command can use `$RUTO_INVOCATION_DIR` to find the original directory.

The profile lists tasks in completion order, with bars relative to the longest task. Each row includes the task's own state check and body. Skipped and failed tasks are marked. A failure preserves the command's exit code and reports only tasks that started. The total excludes parsing and route selection.

### Run independent tasks in parallel

Use `ruto -j 2 check` or `ruto --jobs 2 check` to run at most two ready tasks at once. The default and `-j 1` run tasks sequentially. Declare dependencies whenever tasks share mutable outputs or need a particular order, even for targets listed together on the command line.

```text
build: deps
    echo build
lint: deps
    echo lint
deps:
    echo prepare
test: build
    echo test
check: lint test
```

Ruto validates the whole plan first. It runs `deps` once, then `build` and `lint` can overlap. As soon as `build` succeeds, `test` can start. The final `check` waits for both `lint` and `test`. Each task occupies one slot from its state check through its last command. A skipped task satisfies its dependents. On failure, Ruto stops launching tasks, waits for running tasks to finish and returns the first failure status.

Parallel runs label each output line with `[task]` on its original stream, even in quiet mode. Ruto terminates partial lines and splits lines longer than 64 KiB. Parallel tasks share redirected stdin. On Linux and macOS they receive EOF for terminal input. Use `-j 1` for interactive commands or raw output.

Try `ruto -j 2 --dry-run check` to preview dependencies. With `--json`, read the `jobs` limit and each step's `dependencies`. Completion order can vary.

## Watch files

```sh
ruto --watch test -- --example "reads a file"
ruto --watch --using crystal build test
```

Ruto runs the plan immediately. It polls for files that are created, modified, replaced, renamed or deleted. It waits for a burst of edits to settle and queues one follow-up if files change during a run. Runs never overlap. Very short-lived changes between polls can go unnoticed.

Each run rereads the selected Rutofile, resolves the original targets and dependencies again, and keeps the route options and arguments. Failures appear on stderr and watching continues. If planning fails, Ruto watches the default project scope until it can build a plan again. Use Ctrl+C to stop watching and cancel active work.

By default Ruto watches the Rutofile and all non-hidden files below its directory. Use [watch patterns](/rutofile/#watch-patterns) to narrow the scope and exclude outputs. Combine `--watch` with `-q`, `--verbose` or `--profile` as for a single run. Each profile covers one run. With `--jobs`, tasks can run in parallel within a plan. Ruto waits for all active jobs before starting the next plan.

## Maintain a Rutofile

- `ruto --init` creates a two-line example.
- `ruto --fmt` formats the file in place. Add `--check` to verify formatting without writing.
- `ruto --lint` checks definitions, cycles and unreachable candidates. Add `--check-shell` to parse checks and body lines for all candidates with the host shell without executing them.
- `ruto --completions zsh` prints a completion script. Bash and Fish are also supported.
- `ruto --help` shows all options. `ruto --version` prints the installed version.

After installing completion, type `ruto build test --using ` and press Tab to see the tools that both tasks declare.

## Exit codes

Success returns 0. Ruto reports its own errors with code 2. A failed shell command returns its original exit code, even when that code is 2. Progress and diagnostics go to standard error.

On macOS and Linux, cancellation stops the plan. Ctrl+C in a terminal normally returns 130. In parallel mode or with all three standard streams redirected, Ruto forwards `SIGINT`, `SIGTERM`, and `SIGHUP` to each active command's process group so pipeline stages receive the signal together. Detached jobs need their own cleanup.
