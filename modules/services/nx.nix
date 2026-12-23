# `nx`: rebuild, rollback, preview, deploy... scoped to the machine it runs on
# (script: ../../scripts/nx.sh; `nx` alone prints the help).
{ config, lib, ... }:
let
  # Servers: the NixOS machines with the deployment protocol (modules/services/deploy.nix).
  targets = lib.attrNames (
    lib.filterAttrs (_: system: system.options ? deploy) config.flake.nixosConfigurations
  );
  nxModule =
    {
      config,
      options,
      pkgs,
      ...
    }:
    let
      kind =
        if pkgs.stdenv.hostPlatform.isDarwin then
          "darwin"
        else if options ? deploy then
          "nixos"
        else
          "nixos-local";
    in
    {
      # Where this machine's checkout lives: nx builds it and `nx cd` goes there.
      options.nx.repo = lib.mkOption {
        type = lib.types.str;
        default = "${config.users.users.alice.home}/Developer/nix-config";
      };

      config.environment.systemPackages = [
        (pkgs.writeShellApplication {
          name = "nx";
          # GNU tools on the Mac too, where the system's are BSD.
          # nix, git, ssh, sudo: the system's own (PATH), not pinned copies.
          runtimeInputs = with pkgs; [
            coreutils
            findutils
            gnugrep
            gnused
          ];
          text = ''
            host=${lib.escapeShellArg config.networking.hostName}
            kind=${kind}
            targets=${lib.escapeShellArg (lib.concatStringsSep " " targets)}
            remote=git+ssh://git@github.com/example/nix-config
            repo=${lib.escapeShellArg config.nx.repo}
          ''
          + builtins.readFile ../../scripts/nx.sh;
        })
      ];
    };
in
{
  flake.modules.nixos.base = nxModule;
  flake.modules.darwin.base = nxModule;

  flake.modules.homeManager.base =
    { osConfig, ... }:
    let
      cmds = [
        "rebuild"
        "rollback"
      ]
      ++ lib.optional (osConfig ? deploy) "confirm"
      ++ [
        "changes"
        "generations"
        "deployed"
        "cached"
        "deploy"
        "cd"
        "help"
      ];
    in
    {
      # `nx cd` must change the calling shell's directory.
      programs.fish.functions.nx = ''
        if test "$argv[1]" = cd
            cd ${lib.escapeShellArg osConfig.nx.repo}
        else
            command nx $argv
        end
      '';
      xdg.configFile."fish/completions/nx.fish".text = ''
        set -l cmds ${lib.concatStringsSep " " cmds}
        complete -c nx -f
        complete -c nx -n "not __fish_seen_subcommand_from $cmds" -a "$cmds"
        complete -c nx -n "__fish_seen_subcommand_from deploy; and test (count (commandline -opc)) -eq 2" -a "${lib.concatStringsSep " " targets}"
      '';
    };
}
