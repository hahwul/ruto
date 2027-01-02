+++
toc = true
title = "Installation"
description = "Install Ruto with Homebrew, a Linux package, Chocolatey or a standalone binary. Build from source or add Ruto to a Crystal project."
+++

Use [Homebrew](#homebrew) on macOS or Linux, a [Linux package](#linux-packages) for your distribution, or [Chocolatey on Windows](#windows). You can also [download an archive](#standalone-archives), [build from source](#build-from-source) or [run Ruto in Docker](#docker).

## Homebrew

Homebrew installs the CLI, man page and Bash, Zsh and Fish completions for x86_64 or ARM64. You can run Ruto without installing Crystal.

```sh
brew install hahwul/ruto/ruto
```

[Verify the installation](#verify-the-installation) with `ruto --version`. To update later, run `brew upgrade hahwul/ruto/ruto`.

## Linux packages

On **Arch Linux**, install [Ruto from the AUR](https://aur.archlinux.org/packages/ruto) with `yay -S ruto` or `paru -S ruto`.

For a local install, download `SHA256SUMS` and **one** package from the same [GitHub Release](https://github.com/hahwul/ruto/releases/latest) into an empty directory. Run `uname -m` to choose the right file.

- For `x86_64`, look for `linux-x86_64` in the filename.
- For `aarch64` or `arm64`, look for `linux-arm64`.

In that directory, verify the download with GNU Coreutils. Check that your file reports `OK` before installing.

```sh
sha256sum -c --ignore-missing SHA256SUMS
```

On Alpine with BusyBox, run `sha256sum ruto-v*.apk` instead and compare the hash with the matching line in `SHA256SUMS`.

**Debian or Ubuntu** (`.deb`)

```sh
sudo apt install ./ruto-v*-linux-*.deb
```

**Fedora or RHEL** (`.rpm`)

```sh
sudo dnf install ./ruto-v*-linux-*.rpm
```

**Alpine** (`.apk`) requires `--allow-untrusted` for the unsigned local package. Run this command as root.

```sh
apk add --allow-untrusted ./ruto-v*-linux-*.apk
```

**Snap** (`.snap`) is available only from GitHub Releases. The local file requires `--dangerous` because it has no Snap Store signature. Classic confinement lets tasks use your host tools and project files.

```sh
sudo snap install --dangerous --classic ./ruto-v*-linux-*.snap
```

These files install a single version. To upgrade, download and verify the new package and repeat the install command.

## Nix

For v0.1.0, save the [standalone Nix package](https://github.com/hahwul/ruto/blob/main/packaging/nix/ruto.nix) as `ruto.nix` beside your `shell.nix`. For later releases, download `ruto.nix` from the release assets and verify it against `SHA256SUMS`. The package uses fixed hashes for x86_64 and aarch64 on Linux and Darwin. It includes the CLI, man page and shell completions.

```nix
{ pkgs ? import <nixpkgs> {} }:
pkgs.mkShellNoCC {
  packages = [ (pkgs.callPackage ./ruto.nix {}) ];
}
```

Run `nix-shell --pure --run 'ruto --version'`. For a flake, add `pkgs.callPackage ./ruto.nix {}` to the packages in your development shell. Use a Nixpkgs revision that supports your system. The [CI workflow](https://github.com/hahwul/ruto/blob/main/.github/workflows/nix.yml) pins one tested on all four platforms.

## Windows

Windows support is experimental and targets x86_64. Ruto looks for `bin\sh.exe` in the Git for Windows installation, then for `sh.exe` on your `PATH`.

The [Chocolatey package](https://community.chocolatey.org/packages/ruto) includes Git for Windows as a dependency. Run this in an elevated PowerShell window.

```powershell
choco install ruto
```

For a manual install, download `ruto-v*-windows-x86_64.exe` and `SHA256SUMS` from the same [GitHub Release](https://github.com/hahwul/ruto/releases/latest) into an empty directory. In that directory, compare the hash with the entry for your file.

```powershell
(Get-FileHash .\ruto-v*-windows-x86_64.exe -Algorithm SHA256).Hash.ToLowerInvariant()
Select-String -Path .\SHA256SUMS -SimpleMatch 'windows-x86_64.exe'
```

If the hashes match, rename the file to `ruto.exe` and move it to a directory on your `PATH`. Install [Git for Windows](https://gitforwindows.org/) if you need a shell, then open a new terminal.

## Standalone archives

To install just the CLI without administrator privileges, download `SHA256SUMS` and one archive from the same [GitHub Release](https://github.com/hahwul/ruto/releases/latest) into an empty directory. The `*` stands for the release version.

- **macOS, Apple Silicon** — `ruto-v*-osx-arm64.tar.gz`
- **macOS, Intel** — `ruto-v*-osx-x86_64.tar.gz`
- **Linux, ARM64** — `ruto-v*-linux-arm64.tar.gz`
- **Linux, x86_64** — `ruto-v*-linux-x86_64.tar.gz`

For a scripted download, specify the release tag and platform. This example downloads v0.1.0 for Linux x86_64.

```sh
tag=v0.1.0
release="https://github.com/hahwul/ruto/releases/download/$tag"
curl -fsSLO "$release/ruto-$tag-linux-x86_64.tar.gz"
curl -fsSLO "$release/SHA256SUMS"
```

Verify the archive before extracting it.

- On macOS, run `shasum -a 256 -c --ignore-missing SHA256SUMS`.
- On Linux with GNU Coreutils, run `sha256sum -c --ignore-missing SHA256SUMS`.

Once your archive reports `OK`, extract it and copy the executable.

```sh
tar -xzf ruto-v*.tar.gz
mkdir -p "$HOME/.local/bin"
install -m 755 ruto-v*/ruto "$HOME/.local/bin/ruto"
export PATH="$HOME/.local/bin:$PATH"
```

Add the `export` line to your shell profile to keep Ruto on your `PATH`. The extracted directory also contains `ruto.1` and a `completions/` directory.

## Build from source

On macOS or Linux, install [Crystal](https://crystal-lang.org/install/) 1.22.3 or newer and Shards. Ruto uses only the Crystal standard library.

```sh
git clone https://github.com/hahwul/ruto.git
cd ruto
scripts/install.sh
export PATH="$HOME/.local/bin:$PATH"
```

The installer builds Ruto and installs the CLI, man page and Bash, Zsh and Fish completions under `$HOME/.local`. Add the `export` line to your shell profile. To choose another directory, run `PREFIX="$HOME/tools" scripts/install.sh` and add `$HOME/tools/bin` to your `PATH`.

To keep the binary in the checkout, run `shards build --release` and use `bin/ruto`. With just the Crystal compiler, build the same target directly.

```sh
mkdir -p bin
crystal build --release src/ruto.cr -o bin/ruto
bin/ruto --version
```

## Crystal projects

With Crystal 1.22.3 or newer and Shards, you can install Ruto for a single project. Add it to the project's `shard.yml` under `development_dependencies`.

```yaml
development_dependencies:
  ruto:
    github: hahwul/ruto
```

To use an adjacent checkout, replace `github: hahwul/ruto` with `path: ../ruto`. Run these commands from your project's root. Ruto's [postinstall script](https://github.com/hahwul/ruto/blob/main/shard.yml) compiles the CLI and Shards installs it in `bin/`.

```sh
shards install
bin/ruto --version
```

## GitHub Actions

Install the native CLI on Linux or macOS with the [setup action](https://github.com/hahwul/ruto/blob/main/action.yml). The action checks the requested archive against the release checksums and adds the executable to `PATH` for later steps.

```yaml
steps:
  - uses: actions/checkout@v6
  - uses: hahwul/ruto@dbd4164a4115e47d2eaa9c6c9abf5189a7840756
    with:
      version: '0.1.0'
  - run: ruto --version
  - run: ruto --lint
```

The commit SHA pins the installer. The required version input selects the CLI independently.

## Docker

The [GitHub Container Registry image](https://github.com/hahwul/ruto/pkgs/container/ruto) supports Linux on amd64 and arm64. Run these commands from a project with a Rutofile to lint it and inspect its tasks.

```sh
docker run --rm -v "$PWD:/work:ro" ghcr.io/hahwul/ruto:latest --lint
docker run --rm -v "$PWD:/work:ro" ghcr.io/hahwul/ruto:latest --doctor
```

Ruto sees the tools installed inside the container. The project is mounted read-only at `/work`. Remove `:ro` for tasks that write files.

Use `0.1.0` to pin a release, `0.1` to follow patch releases in that series, or `main` for the development build. To build the image locally, run this from the root of a [Ruto checkout](https://github.com/hahwul/ruto).

```sh
docker build -f packaging/docker/Dockerfile -t ruto:local .
docker run --rm ruto:local --version
```

## Verify the installation

For a CLI on your `PATH`, run this from any directory.

```sh
ruto --version
```

For a local build or Shards install, run `bin/ruto --version` from the project root. To use `ruto` in the quick start, run `export PATH="$PWD/bin:$PATH"` there before changing directories. This applies only to the current shell.

For Docker, use `docker run --rm ghcr.io/hahwul/ruto:latest --version`.

You should see `ruto` followed by the version number. If your shell can't find `ruto`, add the directory containing the binary to your `PATH` and reopen your terminal.

Next, [create and run your first task](/guide/#create-a-task). Ruto uses `/bin/sh` on macOS and Linux and `sh.exe` on Windows.
