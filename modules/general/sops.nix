# Secrets, one rule everywhere: a secret is one line of the machine's
# secrets.yaml (modules/hosts/nixos/<machine>/), or of modules/hosts/secrets.yaml
# when several machines use it (.sops.yaml says who opens which file).
# Edit with `sops <file>`.
#
# Every key of the machine's file and of the shared one is declared here, so a
# feature only reads it: config.sops.secrets.<KEY>.path (a root-only file
# under /run/secrets) or config.sops.placeholder.<KEY> inside sops.templates
# (env files, configs). NixOS machines decrypt with their SSH host key.
{ inputs, ... }:
{
  flake.modules.nixos.base =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      host = ../hosts/nixos + "/${config.networking.hostName}/secrets.yaml";
      common = ../hosts/secrets.yaml;
      # A flat sops YAML file: key names are in clear, values are not.
      keys =
        file:
        lib.concatMap (
          l:
          let
            m = builtins.match "([A-Z0-9_]+): ENC.*" l;
          in
          lib.optional (m != null) (lib.head m)
        ) (lib.splitString "\n" (builtins.readFile file));
      declare =
        file:
        lib.genAttrs (keys file) (_: {
          sopsFile = file;
        });
    in
    {
      imports = [ inputs.sops-nix.nixosModules.sops ];
      sops.package = inputs.sops-nix.packages.${pkgs.stdenv.hostPlatform.system}.sops-install-secrets;
      nix.settings.extra-substituters = [ "https://cache.thalheim.io" ];
      nix.settings.extra-trusted-public-keys = [
        "cache.thalheim.io-1:R7msbosLEZKrxk/lKxf9BTjOOH7Ax3H0Qj0/6wiHOgc="
      ];
      # Let sops-nix notify secret consumers through systemd on rotation.
      sops.useSystemdActivation = true;
      # Machines without a file have no secret, common ones included.
      sops.secrets = lib.mkIf (builtins.pathExists host) (declare common // declare host);
    };
}
