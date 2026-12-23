{
  description = "A home server, a Mac and a VPS, declared as one flake";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    # The Mac's stable branch (tested on darwin), as nix-darwin recommends.
    nixpkgs-darwin.url = "github:NixOS/nixpkgs/nixpkgs-26.11";
    # Newer releases where stable lags, as pkgs.unstable.<name>.
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    import-tree.url = "github:denful/import-tree";

    # AI coding agents, updated daily. No `follows`: it would lose their cache.
    llm-agents.url = "github:numtide/llm-agents.nix";
    # Determinate Nix on every machine (modules/general/nix.nix). No `follows`:
    # Nix comes prebuilt from Determinate's cache.
    determinate.url = "https://flakehub.com/f/DeterminateSystems/determinate/*";
  };

  # Every file under modules/ is a flake-parts module, imported by import-tree
  # (paths containing "/_" are skipped). See AGENTS.md.
  outputs = inputs: inputs.flake-parts.lib.mkFlake { inherit inputs; } (inputs.import-tree ./modules);
}
