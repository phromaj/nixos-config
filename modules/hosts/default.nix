# The Home Manager modules every machine uses. A machine's default.nix lists
# `common`, then only its own extras (tests/test_repository.py enforces both).
{ config, ... }:
let
  inherit (config.flake.modules) homeManager;
in
{
  flake.modules.homeManager.common.imports = with homeManager; [
    fish
    shell
    starship
    helix
    bat
    git
    dev
    claude
    agent-settings
    codex
    opencode
    opencode-cloudflare
    copilot
    pi
    antigravity
    rex
    skills
  ];
}
