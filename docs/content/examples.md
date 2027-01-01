+++
toc = true
title = "Examples"
description = "Use a local compiler or Docker, pick a Node.js package manager, and run Python or Go tests."
+++

Copy a snippet into a project with the matching tools and files. Run `ruto --dry-run` with a task name to inspect the plan first.

## Crystal or Docker

In the [hello project](https://github.com/hahwul/ruto/tree/main/examples/hello), the local build needs Crystal and Shards. When either is unavailable, Ruto can select Docker. The Docker command needs a running engine and a Compose service named `build`.

```rutofile
deps [shards]:
    ? shards check
    shards install

build [crystal]: deps
    crystal build src/app.cr -o app

build [docker]:
    docker compose run --rm build
```

Try two environments. Neither command starts a shell.

```sh
ruto --dry-run --tools crystal,shards,docker build
ruto --dry-run --tools crystal,docker build
```

To see why the second environment selects Docker, run `ruto --why build --tools crystal,docker` in the hello project.

```output
ruto │ Selected  build [docker]
       Simulated tools: crystal, docker

  ✗ build [crystal] (Rutofile:8)
    requires deps
    ↳ deps [shards] (Rutofile:4)
      'shards' missing from simulated tools

  ✓ build [docker] (Rutofile:11)
    found docker (simulated)
```

## Node.js

Match the installer to the lockfile in the project.

```rutofile
deps [pnpm, file:pnpm-lock.yaml]:
    pnpm install --frozen-lockfile

deps [npm, file:package-lock.json]:
    npm ci
```

## Python

Prefer uv when the project has a `pyproject.toml`. Otherwise, run pytest with the active Python interpreter.

```rutofile
test [uv, file:pyproject.toml]:
    uv run pytest "$@"

test [python3]:
    python3 -m pytest "$@"
```

## Go

Group two tasks without adding a shell command to the parent. Run `ruto check` to test, then build.

```rutofile
test [go]:
    go test "$@" ./...

build [go]:
    go build ./...

check: test build
```
