# Restricted CI builder on the servers: Woodpecker steps reach `nix-config-ci`
# through a forced-command SSH key and may only build `ci.targets` of a given
# commit. Each server sets its own `ci` values (its
# configuration.nix).
{
  flake.modules.nixos.server =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.ci;
      ci = pkgs.writeShellApplication {
        name = "nix-config-ci";
        runtimeInputs = [
          config.nix.package
        ]
        ++ (with pkgs; [
          git
          coreutils
          openssh
          jq
          gnugrep
          gnused
        ]);
        # root reads the private repo with the host key
        text = ''
          allowed=${lib.escapeShellArg (lib.concatStringsSep " " cfg.targets)}
          as_root=(/run/wrappers/bin/sudo -H)
        ''
        + builtins.readFile ../../../scripts/ci/nix-uncached.sh
        + builtins.readFile ../../../scripts/ci/builder.sh;
      };
    in
    {
      options.ci = {
        targets = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          description = "What Woodpecker may build here (nix-config-ci).";
        };
        from = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          description = "Source addresses of the Woodpecker steps.";
        };
      };

      config = {
        environment.systemPackages = [ ci ];
        users.users.alice.openssh.authorizedKeys.keys = [
          ''from="${lib.concatStringsSep "," cfg.from}",restrict,command="/run/current-system/sw/bin/nix-config-ci" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKtvxV0o86ADkQVDRSoXDnWQ+FjulBp9AmGCs9iGThTQ nix-config-ci''
        ];
      };
    };
}
