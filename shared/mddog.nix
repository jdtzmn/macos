{ stdenvNoCC, fetchurl }:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "mddog";
  # To update, pick a release at https://github.com/qu8n/mddog/releases,
  # set version without the leading v, and copy each archive's SHA-256 from
  # its .sha256 file in that release into the matching platform entry below.
  version = "2.1.0";

  src = let
    assets = {
      aarch64-darwin = { suffix = "macos-arm64"; sha256 = "e1e892f7425b6d921beaf65ced4e3de0034cfc308967ed91526a6dc624095af6"; };
      x86_64-darwin = { suffix = "macos-x86_64"; sha256 = "4e167a1029c6bbb227ed6b8a9f2960d68db7ad92296d1ecf948832a9202f7034"; };
      aarch64-linux = { suffix = "linux-arm64"; sha256 = "d3f21f34ba4ef00ef6b1eeedc20b38c2c2a91e1970b02baac0f7579929317452"; };
      x86_64-linux = { suffix = "linux-x86_64"; sha256 = "bb82d7a97ebf1fd5fa56237c297215284e92f74f35ad5f2c765061b79ca4709b"; };
    };
    inherit (assets.${stdenvNoCC.hostPlatform.system}) suffix sha256;
    inherit (finalAttrs) version;
  in fetchurl {
    url = "https://github.com/qu8n/mddog/releases/download/v${version}/mdd-${suffix}.tar.gz";
    inherit sha256;
  };

  sourceRoot = ".";
  dontBuild = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 mdd "$out/bin/mdd"
    runHook postInstall
  '';

  meta.mainProgram = "mdd";
})
