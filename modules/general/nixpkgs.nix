# nixpkgs on every machine: unfree allowed, and the overlays of this flake
# (pkgs.agents, pkgs.unstable, plus each custom package's own overlay,
# declared by the feature that uses it, e.g. modules/programs/skills.nix).
{ config, inputs, ... }:
let
  nixpkgs = {
    overlays = builtins.attrValues config.flake.overlays;
    config.allowUnfree = true;
  };

  # Claude Code ahead of llm-agents.nix on the Mac, with the checksum of
  # Anthropic's release manifest. Not on the NixOS machines: this version is in
  # no binary cache, which their CI requires. Ignored once llm-agents ships it;
  # then remove it.
  claudeVersion = "2.1.354";
  newerClaude =
    final: package:
    if
      !final.stdenv.hostPlatform.isDarwin || builtins.compareVersions package.version claudeVersion >= 0
    then
      package
    else
      package.overrideAttrs {
        version = claudeVersion;
        src = final.fetchurl {
          name = "claude-code-${claudeVersion}";
          url = "https://storage.googleapis.com/claude-code-dist-86c565f3-f756-42ad-8dfa-d59b1c096819/claude-code-releases/${claudeVersion}/darwin-arm64/claude";
          sha256 = "249230c523fc20284f09e5f944511769cc4662a0e5799b37dbe545bd8d887618";
        };
      };
in
{
  flake.overlays = {
    # AI agents from llm-agents.nix under pkgs.agents.<name>. Packages are taken
    # as built by numtide (their nixpkgs): that is what makes the cache work.
    agents = final: _prev: {
      agents =
        let
          packages = inputs.llm-agents.packages.${final.stdenv.hostPlatform.system};
        in
        packages // { claude-code = newerClaude final packages.claude-code; };
    };
    # Tools that need a newer release than stable, under pkgs.unstable.<name>.
    unstable = final: _prev: {
      unstable = import inputs.nixpkgs-unstable {
        inherit (final.stdenv.hostPlatform) system;
        config.allowUnfree = true;
      };
    };
  };

  flake.modules.nixos.base = { inherit nixpkgs; };
  flake.modules.darwin.base = { inherit nixpkgs; };
}
