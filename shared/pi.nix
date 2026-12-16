{ config, lib, pkgs, repoDir, ... }:
let
  jq = lib.getExe pkgs.jq;
in
{
  home.file.".pi/agent".source = config.lib.file.mkOutOfStoreSymlink "${repoDir}/shared/config/pi";
  xdg.configFile."billion-context/billion-context.json".source =
    config.lib.file.mkOutOfStoreSymlink "${repoDir}/shared/config/billion-context/billion-context.json";
  # Silences ponytail's "Ponytail loaded" startup toast in pi.
  xdg.configFile."ponytail/config.json".source =
    config.lib.file.mkOutOfStoreSymlink "${repoDir}/shared/config/ponytail/config.json";

  # pi runs `npm install -g pi-web-access` on startup/first-use. nixpkgs'
  # `nodejs` (added in npm-cli-packages.nix) has no writable global-install
  # prefix by default: npm's global prefix defaults to the nodejs package's
  # own Nix store path, which is always read-only ("dr-xr-xr-x", immutable
  # by Nix's design). That makes ANY `npm install -g` fail with EACCES, not
  # just this one package. Point npm's global prefix somewhere writable
  # instead, and make sure whatever npm installs there ends up on PATH.
  #
  # Note: Home Manager has no `programs.npm` module, so we manage `~/.npmrc`
  # directly instead.
  home.file.".npmrc".text = ''
    prefix=${config.home.homeDirectory}/.npm-global
  '';
  home.sessionPath = [ "${config.home.homeDirectory}/.npm-global/bin" ];

  # pi installs its packages with Bun (`npmCommand` in settings.json), and Bun
  # skips lifecycle scripts unless a package is listed in trustedDependencies.
  # glimpseui's postinstall compiles its native macOS window host, so without
  # trust every (re)install leaves it missing ("Glimpse host not found").
  # Trust it so pi's installs build the host, and build it here if it is still
  # missing or older than its Swift source.
  home.activation.buildGlimpseHost = lib.mkIf pkgs.stdenv.isDarwin (
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      piNpmDir=${lib.escapeShellArg "${config.home.homeDirectory}/.pi/agent/npm"}
      piPackageJson="$piNpmDir/package.json"
      if [ -f "$piPackageJson" ] \
        && ! ${jq} -e '(.trustedDependencies // []) | index("glimpseui")' "$piPackageJson" >/dev/null; then
        verboseEcho "Trusting glimpseui lifecycle scripts in $piPackageJson"
        if [[ ! -v DRY_RUN ]]; then
          piPackageJsonTmp=$(mktemp "$piPackageJson.XXXXXX")
          ${jq} '.trustedDependencies = ((.trustedDependencies // []) + ["glimpseui"])' \
            "$piPackageJson" > "$piPackageJsonTmp"
          mv "$piPackageJsonTmp" "$piPackageJson"
        fi
      fi

      glimpseSrc="$piNpmDir/node_modules/glimpseui/src"
      if [ -f "$glimpseSrc/glimpse.swift" ] \
        && { [ ! -x "$glimpseSrc/glimpse" ] || [ "$glimpseSrc/glimpse.swift" -nt "$glimpseSrc/glimpse" ]; }; then
        if /usr/bin/xcode-select -p >/dev/null 2>&1; then
          run /usr/bin/swiftc -O "$glimpseSrc/glimpse.swift" -o "$glimpseSrc/glimpse" \
            || warnEcho "Failed to build the Glimpse host; run 'npm run build:macos' in $piNpmDir/node_modules/glimpseui"
        else
          warnEcho "Skipping the Glimpse host build: Xcode Command Line Tools are not installed"
        fi
      fi
    ''
  );
}
