{ config, pkgs, light, ... }:
let
  homeDir = config.home.homeDirectory;
  billionContextPort = "18922";
in
{
  imports = [
    ../../shared/index.nix
  ];

  # https://nixos.wiki/wiki/FAQ/When_do_I_update_stateVersion
  home = {
    stateVersion = "25.11"; # Nix Darwin README.md says 25.11
    sessionVariables.BILLION_CONTEXT_ATTACH = "http://127.0.0.1:${billionContextPort}";
  };

  # Keep the shared proxy independent of any Pi session.
  launchd.agents.billion-context = {
    enable = true;
    config = {
      Label = "com.jacob.billion-context";
      ProgramArguments = [
        "${pkgs.nodejs_24}/bin/node"
        "${homeDir}/.bun/bin/bili"
        "start"
        "--host"
        "127.0.0.1"
        "--port"
        billionContextPort
      ];
      WorkingDirectory = homeDir;
      KeepAlive = true;
      ThrottleInterval = 10;
      StandardOutPath = "${homeDir}/Library/Logs/billion-context.log";
      StandardErrorPath = "${homeDir}/Library/Logs/billion-context.log";
    };
  };

  ##############################
  # macOS-specific Packages
  ##############################

  home.packages = with pkgs; [
    (callPackage ./ocd.nix { })
    terminal-notifier
    vhs # Terminal demo recording; Nix wrapper supplies ttyd and ffmpeg.
    light.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  ##############################
  # macOS-specific Git Configuration
  ##############################

  # Support for 1Password SSH Signing (macOS only)
  programs.git.signing = {
    signer = "/Applications/1Password.app/Contents/MacOS/op-ssh-sign";
  };
}
