{ lib, stdenvNoCC, fetchurl }:

let
  # scripts/package-metadata.sh refreshes these pins in the release copy.
  version = "0.1.0";
  hashes = {
    linux-arm64 = "b2d9cfc23d66e27246aae64c098071dd75f99a4d151743e2114ccf8210745ec4";
    linux-x86_64 = "29b25ee44c68caf9a393e62aaf9941cbca270d1d063b55b37efa4e6f85aa9e11";
    osx-arm64 = "8d5af2be0a636a5520a9107ce09adea0a287926307ca2cb57d0f8f7bc19f9197";
    osx-x86_64 = "a39306b1b5345f016b4232d0159a0e03e3b916773360b5e8ae1fcc9b5c830913";
  };
  platforms = {
    aarch64-linux = "linux-arm64";
    x86_64-linux = "linux-x86_64";
    aarch64-darwin = "osx-arm64";
    x86_64-darwin = "osx-x86_64";
  };
  system = stdenvNoCC.hostPlatform.system;
  platform = platforms.${system} or (throw "Unsupported Ruto release platform: ${system}");
in
stdenvNoCC.mkDerivation {
  pname = "ruto";
  inherit version;

  src = fetchurl {
    url = "https://github.com/hahwul/ruto/releases/download/v${version}/ruto-v${version}-${platform}.tar.gz";
    sha256 = hashes.${platform};
  };

  # Preserve the signed Darwin executable byte for byte.
  dontFixup = true;
  dontConfigure = true;
  dontBuild = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 ruto "$out/bin/ruto"
    install -Dm644 ruto.1 "$out/share/man/man1/ruto.1"
    install -Dm644 completions/ruto.bash "$out/share/bash-completion/completions/ruto"
    install -Dm644 completions/_ruto "$out/share/zsh/site-functions/_ruto"
    install -Dm644 completions/ruto.fish "$out/share/fish/vendor_completions.d/ruto.fish"
    runHook postInstall
  '';

  meta = {
    description = "Run named tasks using the first available implementation";
    homepage = "https://github.com/hahwul/ruto";
    license = lib.licenses.mit;
    mainProgram = "ruto";
    platforms = builtins.attrNames platforms;
  };
}
