# Ruto packaging

## Builds and publication

[Packages](../.github/workflows/package.yml) checks formatting and specs, then
builds native archives for Linux and macOS on x86_64 and arm64, Linux packages,
Snaps, and the experimental Windows executable and Chocolatey package. It runs
for packaging changes on `main` and pull requests, version tags, and manual
`workflow_dispatch` requests. Build artifacts are retained for 14 days.

Pushing a `vVERSION` tag matching `shard.yml` also calls
[Publish Ruto](../.github/workflows/publish.yml). After all packages and checksums
are ready, it creates a GitHub Release and independently publishes to Homebrew,
AUR, Chocolatey and GHCR. The Packages workflow only uploads artifacts on
branches and pull requests. No credential is needed to build locally.

To retry publication, run **Publish Ruto** on the version tag and provide the
successful **Packages** run ID. It verifies the tag, source revision, workflow,
trigger and checksums before consuming the artifacts. The automatic call uses
the current run after its build and metadata jobs succeed. Reruns can update
assets on an existing release.

| Destination | Package | Secret for publication |
| --- | --- | --- |
| Arch User Repository | `ruto`, x86_64 and aarch64 | `AUR_SSH_PRIVATE_KEY` |
| Homebrew | `hahwul/homebrew-ruto`, formula `ruto` | `RUTO_PUBLISH_TOKEN` |
| Chocolatey | `ruto`, x86_64 | `CHOCOLATEY_KEY` |
| GitHub Container Registry | `ghcr.io/hahwul/ruto`, linux/amd64 and linux/arm64 | Built-in `GITHUB_TOKEN` with `packages: write` |

Store ownership and approval are managed separately from these workflows.

The amd64 and arm64 `.snap` files are distributed only through GitHub Releases.
Snap Store uploads are disabled. Ruto uses classic confinement because tasks
launch host executables and use host projects.

## Container images

[GHCR Publish](../.github/workflows/publish-ghcr.yml) builds `:main` from
source when the CLI, version, Docker recipe or workflow changes on `main`.
For releases, each native runner verifies its Linux archive against
`SHA256SUMS` and uses the packaged executable in the Alpine image. Both
images must pass `ruto --version` before the workflow publishes a shared tag.

The latest GitHub release gets the full version, minor version and `latest`
tags (for example, `0.1.0`, `0.1` and `latest`). To publish an existing release
without resubmitting other packages, run **GHCR Publish** on `main` with its
version. An older release gets only its full version tag.

```sh
gh workflow run publish-ghcr.yml --ref main -f version=v0.1.0
```

## Local builds

Run commands from the repository root. All products go to `dist/` unless
specified otherwise. Use an empty output directory per version.

- **macOS** — `scripts/package.sh` links the Homebrew PCRE2 and Boehm GC
  archives statically and checks the result with `otool`. The executable is
  ad-hoc signed. It has no Apple Developer ID signature or notarization.
- **Linux** — `scripts/package.sh` runs Crystal in an Alpine Docker container,
  checks for static linkage, and smoke-tests the native executable. Run
  `packaging/linux/package.sh` to build DEB, RPM and APK with nFPM. It uses
  a local `nfpm` or a pinned Docker image. The optional argument selects an
  existing `arm64` or `x86_64` archive. `bin/ruto package` chains these steps.
- **Windows** — On a Windows x64 builder with Crystal, Git for Windows,
  PowerShell and Chocolatey, run `./packaging/windows/package.ps1`. It builds
  the executable, runs a shell task and uses the binary's SHA-256 for the
  local package. Installing the resulting nupkg requires the corresponding
  GitHub release asset. Packing never submits the package.
- **Snap** — On a clean Linux builder with Snapcraft, unpack one matching
  Linux tarball into `snap-payload/` with `--strip-components=1`. Run
  `snapcraft pack` using [snapcraft.yaml](../snap/snapcraft.yaml). The
  payload includes the same static executable used for other Linux packages.
- **Container** — `docker build -f packaging/docker/Dockerfile -t ruto:local .`
  builds an Alpine CLI image. Commands see tools and files inside the
  container. Use a project mount at `/work`.
- **Source installation** — `PREFIX="$HOME/.local" scripts/install.sh` builds
  with Shards and installs the executable, man page and completions. Set
  `DESTDIR` to stage installation in an isolated directory.

Each Unix archive contains the CLI, README, license, man page and Bash, Zsh
and Fish completions. The filename is `ruto-vVERSION-PLATFORM-CPU.tar.gz`,
where platforms are `osx` and `linux`, and CPUs are `x86_64` and `arm64`.

After collecting all four archives and optional platform packages in
`dist/`, run `scripts/package-metadata.sh`. It renders the Homebrew formula
and AUR PKGBUILD from local checksums, checks their syntax, and produces and
verifies `SHA256SUMS`. The templates in the repository require rendering.
The release URLs in the generated files become usable only after the matching
assets are published. Keep the same bytes across all channels.

## Nix release package

The [standalone package](nix/ruto.nix) pins v0.1.0 for the four supported
Linux and Darwin systems. The [Nix workflow](../.github/workflows/nix.yml)
tests each platform in a pure shell with a fixed Nixpkgs revision that
supports Intel Macs. To test the checked-in expression locally, run

```sh
nix-shell --pure -p 'callPackage ./packaging/nix/ruto.nix {}' --run 'ruto --version'
```

`scripts/package-metadata.sh` generates `dist/ruto.nix` from that expression,
substituting the release version and hashes of the four new archives. It
checks every pin and includes the expression in `SHA256SUMS`. The release
copy works with `pkgs.callPackage` on its own. Users can replace the file
to upgrade without maintaining an archive mapping.

## Validation

Run `bin/ruto package-check` with actionlint and ShellCheck installed. Run
`bin/ruto check` for local specs and Rutofile checks. The editor checks are
`bin/ruto grammar` and `bin/ruto vsix`. Package builds, editor checks and
release tooling are separate from the core Crystal test suite.
