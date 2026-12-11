{ pkgs, light, ... }:
{
  imports = [
    ../../shared/index.nix
  ];

  # https://nixos.wiki/wiki/FAQ/When_do_I_update_stateVersion
  home = {
    stateVersion = "25.11"; # Nix Darwin README.md says 25.11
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
