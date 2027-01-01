+++
toc = true
title = "Quick start"
description = "Install Ruto, compare a local build with Docker and run your first task."
+++

Two teammates type `ruto build`. One builds locally and the other uses Docker. Try both routes from a single checkout.

## Install Ruto

On macOS or Linux, install Crystal 1.22.3 or newer and Shards. From a checkout of [Ruto](https://github.com/hahwul/ruto), run the installer to build the CLI and install the man page and shell completions.

```sh
scripts/install.sh
export PATH="$HOME/.local/bin:$PATH"
ruto --version
```

Add the `export` line to your shell profile to keep Ruto on your path. If you prefer a local binary, run `shards build --release` and use `bin/ruto` from the repository root.

## Compare two build routes

Stay in the checkout and select the [hello example](https://github.com/hahwul/ruto/blob/main/examples/hello/Rutofile) with `-f`. Each `--tools` list simulates the executables on one machine. You can try this without Docker installed.

```sh
ruto -f examples/hello/Rutofile --why build --tools crystal,shards,docker
ruto -f examples/hello/Rutofile --why build --tools crystal,docker
```

The first command shows `build → crystal`. The local build comes first and its prerequisite, `deps`, can use Shards.

The second shows `build → docker`. Crystal is still present, but the `deps` line tells you why the local build was skipped. Look for `'shards' missing from simulated tools`.

`--why` runs no checks or task commands. Omit `--tools` to see which route Ruto would choose on your machine.

## Create a task

In an empty project directory, run `ruto --init`. It creates a file named `Rutofile` with two lines. If a file with that name already exists in any capitalization, Ruto leaves it untouched.

```rutofile
hello:
    echo 'Hello, Ruto!'
```

## Run it

```sh
ruto hello
```

You should see `Hello, Ruto!`. Run `ruto` by itself to see all tasks and their descriptions. From a subdirectory, Ruto searches upward for the nearest Rutofile and runs commands from its directory.

## Add another way

Replace the file with two versions of the same task.

```rutofile
hello [python3]:
    python3 -c 'print("Hello from Python!")'

hello:
    echo 'Hello from the shell!'
```

Preview each outcome before running any commands.

```sh
ruto --dry-run --tools python3 hello
ruto --dry-run --without python3 hello
```

Ruto checks declarations in order. When Python is missing, it chooses the plain shell version. If Python starts and fails, Ruto returns that exit code.

Only run Rutofiles you trust. A state check can execute any shell command.

## File names

Ruto recognizes `Rutofile`, `rutofile`, `RUTOFILE` and mixed case. Automatic discovery only matches the extensionless name. If several spellings coexist in a directory, `Rutofile` wins. If several match without that exact spelling, choose one with `ruto -f rutofile hello`.

For a custom name, use `ruto -f tasks.ruto hello`. The file always uses Ruto syntax. Ruto does not parse YAML.

## Editor highlighting

The [VS Code extension](https://github.com/hahwul/ruto/tree/main/editors/vscode) highlights task names, conditions, dependencies, state checks and shell commands. With Node and `vsce` installed, run `bin/ruto vsix` from the Ruto checkout and choose **Extensions: Install from VSIX** to open `bin/ruto.vsix`.

For other editors, the [Tree-sitter grammar](https://github.com/hahwul/ruto/tree/main/editors/tree-sitter-ruto) includes highlight and shell injection queries.
