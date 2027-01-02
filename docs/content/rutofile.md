+++
toc = true
title = "Rutofile syntax"
description = "Define commands, conditions, dependencies and state checks in a plain text file."
+++

Start with a name and a colon. Indent each shell command beneath the task. A comment directly above a task gives it a description in `ruto --list`.

```rutofile
# Run Crystal specs with optional arguments.
test [crystal]: deps
    crystal spec "$@"

deps [shards]:
    ? shards check
    shards install
```

## Task aliases

Add one `# @alias NAME` per line to the comment block directly above a task. A blank line ends the block.

```rutofile
# @alias t
# @alias spec
# Run the tests.
test [crystal]:
    crystal spec "$@"

test [docker]:
    docker compose run --rm test "$@"

check: t
```

Use `ruto t -- --verbose` or `ruto spec -- --verbose` to pass the same arguments as `ruto test -- --verbose`. Both aliases cover all routes, including the Docker route. Try `ruto --dry-run --using docker t` to preview it.

Aliases work in dependencies and inspection commands. Ruto runs each task once, even if you request both `check` and `test`. The list shows `test (t, spec)` and shell completion offers all three names.

Alias names are case-sensitive and follow task naming rules. An alias cannot match a task name or belong to two different tasks. Repeating it for the same task is fine.

## Private tasks

Put `# @private` above any declaration to hide a task and its aliases from lists, completion and the editor picker. A leading underscore has no special meaning. Private tasks remain callable by name and visible in dependency trees, dry runs and diagnostics.

## Task groups

Put `# @group NAME` in the comment block directly above a task. Repeat the annotation for each group. A blank line ends the block.

```rutofile
# @group Development
# @group Quality checks
# Run the specs.
test [crystal]:
    crystal spec

test [docker]:
    docker compose run --rm test
```

Run `ruto` to see both sections or `ruto --group "Quality checks"` to filter the list. Group names are case-sensitive. The two implementations of `test` share their groups. Running `ruto test` still selects the first available route.

Ruto lists ungrouped tasks first, then groups in declaration order. Without annotations, the list stays flat.

## Conditions

Use square brackets to name an executable on `PATH`. Separate conditions with commas. Each one must match. An unguarded task needs only its dependencies.

```rutofile
build [crystal, shards]:
    shards build

build [docker, file:compose.yaml]:
    docker compose run --rm build
```

- `[crystal]` looks for an executable. It does not test the command.
- `[os:macos]`, `[os:linux]` and `[os:windows]` select a platform.
- `[file:compose.yaml]` checks for a regular file relative to the Rutofile before any task runs. Use a state check to test an artifact after its prerequisites finish.

## Dependencies

List prerequisites after the colon, separated by spaces. Ruto resolves the entire plan before starting a shell. Dependencies run from left to right by default. For [parallel runs](/cli/#run-independent-tasks-in-parallel), declare any required ordering as dependencies. Shared tasks run once per invocation.

```rutofile
release: build test
    ./scripts/release.sh
```

If no route to a dependency works, Ruto tries the next declaration of its parent. Once execution starts, a failing command stops the run. Ruto never switches routes after a runtime failure.

## Watch patterns

Add `# @watch` above a task to choose the files that trigger [watch mode](/cli/#watch-files). The annotation alone never starts a watcher.

```rutofile
# @watch src/**/*.cr spec/**/*.cr
# @watch !src/generated/**
test [crystal]:
    crystal spec "$@"
```

Separate patterns with whitespace. Use paths relative to the Rutofile with `/` separators. Use `*` for any part of a filename, `?` for one character and `**/` for zero or more directories. For example, `src/**/*.cr` matches both `src/app.cr` and `src/lib/io.cr`. Absolute paths, parent references, character classes and brace expansions are unsupported.

Ruto combines the patterns on all selected declarations, including prerequisites. Without an inclusion pattern it uses `**/*`, which skips hidden files and directories. Prefix a pattern with `!` to exclude matches across the plan. For example, `# @watch !dist/** !build.log` keeps generated output from triggering another build. The selected Rutofile is always watched.

## State checks

Before running the first task, Ruto uses the shell’s parse-only mode to check each selected command and state check separately. A syntax error stops the entire plan. Dry runs start no shells.

Put a single `?` command before the body. Ruto runs it after all dependencies. Exit code 0 skips the body. Any other normal exit code runs the body.

```rutofile
deps [shards]:
    ? shards check
    shards install
```

## Shell arguments

On macOS and Linux each line runs in its own `/bin/sh -c` shell. Ruto rejects a leading indented shebang, here-documents and an unquoted, unescaped backslash at the end of a command or check. Use a single line or an external script. Put `cd` and the command that needs it on one line.

Run `ruto test -- --example "reads a file"` to pass arguments to the last requested task. Quoted `"$@"` keeps argument boundaries intact.

Append `($@)` to a dependency name to forward arguments to that prerequisite. In `package: clean prepare($@)`, only `prepare` receives the arguments passed to `package`. Mark each dependency that needs them. A shared task runs once. Conflicting argument lists stop planning.

Use a fixed argument to give a common invocation its own task name.

```rutofile
# @args 1
# @arg 1 quick|full
check:
    printf 'mode=%s\n' "$1"

quick: check(quick)
```

Run `ruto --dry-run quick` to see `check` receive `quick`. To combine fixed arguments with the caller's arguments, use `test(quick,$@,--quiet)`. If the caller receives `"sample one"`, then `test` receives three arguments in order, `quick`, `sample one` and `--quiet`. With no caller arguments, only `quick` and `--quiet` remain.

Separate arguments with commas and omit spaces. Each literal can contain ASCII letters, digits and `_ . + / : = -`. You can use `$@` once per dependency. Ruto passes the values directly without evaluating shell expressions.

## Argument validation

Describe what the task does in a comment and put its allowed values in `@arg`. The task list prints literal choices below the description. Positions up to the minimum count in `@args` use `<…>` for required values. Other positions use `[…]` for optional values, including when `@args` is absent.

```rutofile
# Generate a report.
# @args 1..2
# @arg 1 debug|release
# @arg 2 /[0-9]+/
report: prepare($@)
    printf '%s\n' "$@"

# @private
prepare:
    echo "Preparing $1"
```

Run `ruto report -- debug` or `ruto report -- release 3`. The first argument is required. The optional second argument must contain only digits. Ruto checks all selected declarations before any state check or body runs. With `ruto report -- release -1`, even `prepare` stays idle.

Use `# @args 1` for exactly one argument, `0..2` for up to two, or `1..` for at least one. Without a count, any number is allowed. Each `# @arg` checks one supplied position, starting at 1. Choose literal values separated by `|` or a slash-delimited regular expression that matches the whole value. Tab completion after `--` suggests literal choices. Use `ruto --show report` for usage.

## Paths from a subdirectory

Ruto starts each command in the directory containing the chosen Rutofile. It passes arguments unchanged. Checks and commands can use `$RUTO_INVOCATION_DIR` to read a path relative to the directory where you invoked Ruto.

```rutofile
read:
    cd "$RUTO_INVOCATION_DIR" && cat "$1"
```

Run `ruto read -- "my notes.txt"` from the folder containing your file.
