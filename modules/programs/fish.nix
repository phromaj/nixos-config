# fish: login shell everywhere. Portable commands live in shell.nix.
let
  loginShell =
    { pkgs, ... }:
    {
      programs.fish.enable = true;
      users.users.alice.shell = pkgs.fish;
    };
in
{
  flake.modules.nixos.base = {
    imports = [ loginShell ];
    # NixOS aliases conflict with the eza shortcuts in Home Manager.
    programs.fish.shellAliases = {
      ls = null;
      l = null;
      ll = null;
    };
  };
  flake.modules.darwin.base = loginShell;

  flake.modules.homeManager.fish =
    { lib, pkgs, ... }:
    {
      # The fish module turns on man page caches for its completions, but on macOS
      # man comes from the system (programs.man.package is null): nothing to cache.
      programs.man.generateCaches = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin false;

      programs.fish = {
        enable = true;

        shellInit = ''
          fish_add_path --prepend "$HOME/.local/bin"

          # Local shell credentials, KEY=VALUE, outside Git.
          if test -r ~/.config/secrets.env
              for line in (string match -rv '^\s*(#|$)' < ~/.config/secrets.env)
                  set -l kv (string split -m1 = -- (string replace -r '^export\s+' "" -- $line))
                  set -gx $kv[1] (string trim -c "\"'" -- $kv[2])
              end
          end
        '';

        interactiveShellInit = ''
          set -g fish_greeting
          # fish 4.x: no TTY queries before each prompt (hung after TUIs).
          if not contains -- no-query-term $fish_features
              set -Ua fish_features no-query-term
          end

          if test -f ~/.orbstack/shell/init2.fish
              source ~/.orbstack/shell/init2.fish
          end
        '';
      };
    };
}
