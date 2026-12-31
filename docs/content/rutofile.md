+++
title = "Rutofile syntax"
description = "Define commands, conditions, dependencies and state checks in a plain text file."
+++

Start with a name and a colon. Indent each shell command beneath the task. A comment directly above a task gives it a description in `ruto --list`.

```text
# Run Crystal specs with optional arguments.
test [crystal]: deps
    crystal spec "$@"

deps [shards]:
    ? shards check
    shards install
```

## Conditions

Use square brackets to name an executable on `PATH`. Separate conditions with commas. Each one must match. An unguarded task needs only its dependencies.

```text
build [crystal, shards]:
    shards build

build [docker, file:compose.yaml]:
    docker compose run --rm build
```

- `[crystal]` looks for an executable. It does not test the command.
- `[os:macos]`, `[os:linux]` and `[os:windows]` select a platform.
- `[file:compose.yaml]` checks for a regular file relative to the Rutofile before any task runs. Use a state check to test an artifact after its prerequisites finish.

## Dependencies

List prerequisites after the colon, separated by spaces. Ruto resolves the entire plan before starting a shell. Dependencies run from left to right. Shared tasks run once per invocation.

```text
release: build test
    ./scripts/release.sh
```

If no route to a dependency works, Ruto tries the next declaration of its parent. Once execution starts, a failing command stops the run. Ruto never switches routes after a runtime failure.

## State checks

Put a single `?` command before the body. Ruto runs it after all dependencies. Exit code 0 skips the body. Any other normal exit code runs the body.

```text
deps [shards]:
    ? shards check
    shards install
```

## Shell arguments

On macOS and Linux each line runs in its own `/bin/sh -c` shell. Put `cd` and the command that needs it on one line.

Run `ruto test -- --example "reads a file"` to pass arguments to the last requested task. Quoted `"$@"` keeps argument boundaries intact.

## Paths from a subdirectory

Ruto starts each command in the directory containing the chosen Rutofile. It passes arguments unchanged. Checks and commands can use `$RUTO_INVOCATION_DIR` to read a path relative to the directory where you invoked Ruto.

```text
read:
    cd "$RUTO_INVOCATION_DIR" && cat "$1"
```

Run `ruto read -- "my notes.txt"` from the folder containing your file.
