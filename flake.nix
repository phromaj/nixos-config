{
  description = "A home server, a Mac and a VPS, declared as one flake";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    # The Mac's stable branch (tested on darwin), as nix-darwin recommends.
    nixpkgs-darwin.url = "github:NixOS/nixpkgs/nixpkgs-26.11";
    # Newer releases where stable lags, as pkgs.unstable.<name>.
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.11";
      inputs.nixpkgs.follows = "nixpkgs-darwin";
    };
    # Installs and pins Homebrew itself (modules/hosts/darwin/macbook/homebrew.nix).
    nix-homebrew.url = "github:zhaofengli/nix-homebrew";

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Use the same nixpkgs as the signed installer in the upstream cache.
    sops-nix.url = "github:Mic92/sops-nix";
    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/stable.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # The web stack's start page (modules/web-stack/portal.nix).
    portal = {
      url = "github:phromaj/portal";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    import-tree.url = "github:denful/import-tree";
    # Generates and installs the Git hooks (modules/general/git-hooks.nix).
    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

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
