{ config, repoDir, ... }:
{
  xdg.configFile."opencode".source = config.lib.file.mkOutOfStoreSymlink "${repoDir}/shared/config/opencode";

  # Rex has its own tabs, but OpenCode's `tabs.mode: auto` doesn't recognize Rex.
  programs.fish.functions.opencode = {
    description = "Launch OpenCode, hiding its session tabs inside Rex";
    body = ''
      if set -q REX_SESSION
          OPENCODE_CLI_CONFIG_CONTENT='{"tabs":{"mode":"off"}}' command opencode $argv
      else
          command opencode $argv
      end
    '';
  };
}
