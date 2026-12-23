# flake-parts itself: the systems the flake builds for, the formatter, and
# `flake.modules.<class>.<name>`, the modules this repo is made of (classes
# nixos, darwin, homeManager). Every feature file adds to some of them; hosts
# (modules/hosts/) import the ones they use. A name nobody imports fails the
# repository test (tests/test_repository.py), so a typo cannot go unnoticed.
{ inputs, ... }:
{
  imports = [ inputs.flake-parts.flakeModules.modules ];

  systems = [
    "x86_64-linux"
    "aarch64-linux"
    "aarch64-darwin"
  ];

  perSystem =
    { pkgs, ... }:
    {
      formatter = pkgs.nixfmt;
    };
}
