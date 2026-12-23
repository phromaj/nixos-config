# Prompt: starship's gruvbox-rainbow preset, plus a few overrides.
{
  flake.modules.homeManager.starship = {
    programs.starship = {
      enable = true;
      presets = [ "gruvbox-rainbow" ];
      settings = {
        # Time to scan files in the current directory (default 30 ms)
        scan_timeout = 100;
        # Allow cold starts of version probes such as node --version.
        command_timeout = 1500;
        username.format = "[ $user ]($style)";
        # direnv itself is silent (dev.nix): its state shows on the right.
        # ✓ loaded, ? run `direnv allow`, ✗ denied, no sign: allowed, not loaded.
        right_format = "$direnv";
        direnv = {
          disabled = false;
          format = "[$symbol$loaded$allowed]($style)";
          symbol = "env ";
          style = "bold blue";
          loaded_msg = "✓";
          unloaded_msg = "";
          allowed_msg = "";
          not_allowed_msg = "?";
          denied_msg = "✗";
        };
        os.symbols = {
          Macos = "󰀵  ";
          NixOS = " ";
        };
      };
    };
  };
}
