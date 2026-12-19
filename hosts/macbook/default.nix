{
  pkgs,
  light,
  repoDir ? null,
  separateAdminAccount ? false,
  machine ? { },
  ...
}:
let
  keepAwakeOnAc = (machine.power or { }).keep_awake_on_ac or false;
  screenshotDirectory = "/Users/jacob/Downloads";
  normalizeScreenshotNames = pkgs.writeShellScript "normalize-screenshot-names" ''
    set -eu
    shopt -s nullglob

    for source in "${screenshotDirectory}"/Screenshot\ *; do
      [ -f "$source" ] || continue

      filename="''${source##*/}"
      target="''${source%/*}/''${filename// /_}"

      if [ "$source" != "$target" ] && [ ! -e "$target" ]; then
        /bin/mv "$source" "$target"
      fi
    done
  '';
  dockerPruneLog = "/Users/jacob/Library/Logs/docker-prune.log";
  # OrbStack is often stopped at 03:00, so start it for the prune and stop it
  # again only if this job started it.
  dockerPrune = pkgs.writeShellScript "docker-prune" ''
    set -u
    PATH=/opt/homebrew/bin:/usr/local/bin:/etc/profiles/per-user/jacob/bin:$PATH
    log() { printf '[%s] %s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$*"; }
    disk() { du -sk "$HOME/Library/Group Containers/HUAQ24HBR6.dev.orbstack/data" 2>/dev/null | awk '{printf "%.1f GiB", $1/1048576}'; }

    log "Docker prune started (OrbStack data: $(disk))"
    started=false
    if [ "$(orb status 2>/dev/null)" != "Running" ]; then
      log "Starting OrbStack"
      orb start || { log "Docker prune finished (exit=1): OrbStack did not start"; exit 1; }
      started=true
    fi
    for _ in $(seq 60); do docker info >/dev/null 2>&1 && break; sleep 2; done

    # docker rejects --volumes with the until filter, so prune volumes separately.
    docker system prune -af --filter 'until=168h' && docker volume prune -af
    status=$?

    if [ "$started" = true ]; then
      log "Stopping OrbStack"
      orb stop || true
    fi
    log "Docker prune finished (exit=$status, OrbStack data: $(disk))"
    exit "$status"
  '';
in
{
  # Disable nix because we're using Determinate Nix
  nix.enable = false;

  # Set state version
  system.stateVersion = "25.11";

  ##############################
  # Shell
  ##############################

  environment.shells = [ pkgs.fish ];

  # Yes, you do need to enable fish in nix-darwin and home-manager.. sigh
  programs.fish.enable = true;

  ##############################
  # User
  ##############################

  users.users.jacob = {
    name = "jacob";
    home = "/Users/jacob";
    shell = pkgs.fish;
    ignoreShellProgramCheck = true;
  };

  system.primaryUser = "jacob";

  ##############################
  # Remote Login (SSH)
  ##############################

  # Key-only SSH; authorized keys live in ~/.ssh/authorized_keys, not the repo.
  services.openssh = {
    enable = true;
    extraConfig = ''
      AuthenticationMethods publickey
      PasswordAuthentication no
      KbdInteractiveAuthentication no
      PermitRootLogin no
      AllowUsers jacob
      MaxAuthTries 3
    '';
  };

  ##############################
  # System Defaults
  ##############################

  # Dock
  system.defaults.dock.autohide = true;

  # Desktop
  # Disable standard click to show desktop
  system.defaults.WindowManager.EnableStandardClickToShowDesktop = false;

  # Windows
  # Disable window margins (set window resize increments to 0)
  system.defaults.WindowManager.EnableTiledWindowMargins = false;

  # Disable cmd + space for Spotlight (requires restart)
  system.defaults.CustomUserPreferences = {
    "com.apple.symbolichotkeys" = {
      AppleSymbolicHotKeys = {
        # 60 is "Select the previous input source" (Ctrl+Space)
        "60" = {
          enabled = false;
        };
        # 64 is the configuration entry for Spotlight search
        "64" = {
          enabled = false;
        };
      };
    };
    "com.apple.Siri" = {
      # Disable keyboard shortcut invocation for Siri (e.g. double-press Command)
      KeyboardShortcutSAE = {
        enabled = false;
      };
      # Keep the legacy Siri shortcut path disabled as well
      KeyboardShortcutPreSAE = {
        enabled = false;
      };
    };
    "com.apple.screencaptureui" = {
      thumbnailExpiration = 60.0;
    };
  };

  # Save screenshots to Downloads and normalize their names as they appear.
  system.defaults.screencapture.location = screenshotDirectory;

  launchd.user.agents.normalize-screenshot-names = {
    serviceConfig = {
      Label = "com.jacob.normalize-screenshot-names";
      ProgramArguments = [ "${normalizeScreenshotNames}" ];
      WatchPaths = [ screenshotDirectory ];
      RunAtLoad = false;
      ThrottleInterval = 1;
    };
  };

  ##############################
  # Scheduled maintenance
  ##############################

  # Daily Docker prune. Runs at 03:00 local time. launchd runs missed jobs
  # on next wake when the machine was asleep at the scheduled time.
  launchd.user.agents.docker-prune = {
    serviceConfig = {
      Label = "com.jacob.docker-prune";
      ProgramArguments = [ "${dockerPrune}" ];
      StartCalendarInterval = [
        { Hour = 3; Minute = 0; }
      ];
      RunAtLoad = false;
      StandardOutPath = dockerPruneLog;
      StandardErrorPath = dockerPruneLog;
    };
  };

  ##############################
  # Power (opt-in per machine)
  ##############################

  # Set power.keep_awake_on_ac in machine.toml to keep this Mac awake with the
  # lid closed while on AC, so it stays reachable (for example Rex). caffeinate -s
  # only asserts on AC power, so the Mac still sleeps normally on battery.
  launchd.user.agents.keep-awake-on-ac = pkgs.lib.mkIf keepAwakeOnAc {
    serviceConfig = {
      Label = "com.jacob.keep-awake-on-ac";
      ProgramArguments = [ "/usr/bin/caffeinate" "-s" ];
      RunAtLoad = true;
      KeepAlive = true;
    };
  };

  # Wake for network access only on the power adapter. On battery it just keeps
  # the Wi-Fi chip armed and drains power; AC wake is moot while the Mac stays awake.
  # The machine.toml line reflects the evaluated config, so it only prints when the
  # keep-awake agent is actually part of what was applied.
  system.activationScripts.postActivation.text = ''
    /usr/bin/pmset -b womp 0
  '' + pkgs.lib.optionalString keepAwakeOnAc ''
    printf '\033[1;32m==> machine.toml: power.keep_awake_on_ac = true (keep-awake-on-ac agent installed)\033[0m\n'
  '';

  ##############################
  # Home Manager
  ##############################

  home-manager.useGlobalPkgs = true;
  home-manager.useUserPackages = true;
  # nix-darwin module equivalent of `home-manager switch -b backup`: renames
  # pre-existing files/directories that collide with a managed path instead
  # of refusing to switch.
  home-manager.backupFileExtension = "backup";
  home-manager.extraSpecialArgs = {
    inherit repoDir light;
    enableSprite = true;
  };
  home-manager.users.jacob = {
    imports = [ ./home.nix ];
  };

  ##############################
  # Nix-Homebrew (installs homebrew)
  ##############################

  nix-homebrew = {
    # Install Homebrew under the default prefix
    enable = true;

    # Apple Silicon Only: Also install Homebrew under the default Intel prefix for Rosetta 2
    enableRosetta = true;

    # User owning the Homebrew prefix
    user = "jacob";
    autoMigrate = true;
    # Trust third-party taps required by the declarative Homebrew packages.
    trust.taps = [
      "anomalyco/tap"
      "datadog-labs/pack"
      "entireio/tap"
      "oven-sh/bun"
      "smarzban/tap"
    ];
  };

  ##############################
  # Homebrew (installs dependencies)
  ##############################

  homebrew = {
    enable = true;
    # When running from a separate admin account, install casks to user's Applications folder
    caskArgs.appdir =
      if separateAdminAccount then "/Users/jacob/Applications" else "/Applications";
    taps = [
      "anomalyco/tap"
      "datadog-labs/pack"
      "entireio/tap"
      "oven-sh/bun"
      "smarzban/tap"
    ];
    brews = [
      # Prefer Homebrew for faster-moving CLI releases that lag in nixpkgs.
      # Programming
      "agent-browser"
      "aoe"
      "asdf"
      "temporal"
      "uv"
      "bun"
      "rustup"
      "wasm-pack"
      "beads"
      "datadog-labs/pack/pup"
      "smarzban/tap/tsk"
 
      # CLI File Explorer
      "yazi"
      "fd" # File Searching
      "poppler" # PDF preview
      "jq" # JSON preview
      "ffmpeg" # Video thumbnails
      "resvg" # SVG preview
    ];
    casks = [
      # Productivity
      "bettertouchtool"
      "alfred"
      "raycast"
      "alt-tab"
      "homerow"
      "betterdisplay"
      "linear"

      # Design
      "kap"
      "openscreen"
      "figma"

      # AI Tools
      # Manually install Chorus
      "jan"

      # Writing
      "notion"

      # Browser
      "brave-browser"
      "terminal-browser"

      # Music
      "spotify"

      # Programming
      "cursor"
      "visual-studio-code"
      "zed"
      "1password-cli"
      "tower"
      "orbstack"
      "cmux"
      "ghostty"
      "conductor"
      "bruno"
      "dbeaver-community"
      "anomalyco/tap/hex"

      # Work
      "slack"
      "entireio/tap/entire"
    ] ++ (if !separateAdminAccount then [
      # These casks require sudo during install
      "tailscale-app"
      "wezterm@nightly"
      "zoom"
      "nordvpn"
      "session-manager-plugin"
    ] else []);
  };

  ##############################
  # Fonts
  ##############################

  fonts = {
    packages = [ pkgs.nerd-fonts.jetbrains-mono ];
  };

  ##############################
  # Ensure Rosetta 2 is available for the Done.fish plugin without blocking activation.
  ##############################

  system.activationScripts.extraActivation.text = ''
    if ! /usr/sbin/pkgutil --pkg-info com.apple.pkg.RosettaUpdateAuto >/dev/null 2>&1; then
      /usr/sbin/softwareupdate --install-rosetta --agree-to-license \
        || echo "Warning: Rosetta 2 installation was unavailable; continuing activation." >&2
    fi
  '';

}
