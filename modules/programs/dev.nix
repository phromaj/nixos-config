# Languages, toolchains and code tools. Nix provides the global toolchains;
# mise stays available for project-pinned versions (mise.toml) and tasks.
{
  flake.modules.homeManager.dev =
    {
      config,
      pkgs,
      lib,
      ...
    }:
    {
      # Go reads ~/.config/go/env on every call (shell, agents, systemd units),
      # so its module cache and GOPATH stay out of the default ~/go.
      programs.go = {
        enable = true; # fetches the toolchain a go.mod requires (GOTOOLCHAIN=auto)
        env = {
          GOPATH = "${config.xdg.dataHome}/go";
          GOMODCACHE = "${config.xdg.cacheHome}/go/mod";
        };
      };

      # Activated in the shells (fish hook): applies a project's mise.toml on cd.
      programs.mise.enable = true;
      # Per-project dev shells (`use flake` in .envrc), loaded on cd.
      programs.direnv = {
        enable = true;
        nix-direnv.enable = true;
        silent = true; # no list of exported variables on every cd
      };

      # Run a new macOS Node binary once before Starship queries it on the first prompt.
      home.activation.warmNode = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin (
        lib.hm.dag.entryAfter [ "linkGeneration" ] ''
          run ${lib.getExe pkgs.nodejs_latest} --version >/dev/null
        ''
      );

      home.packages = with pkgs; [
        # runtimes, package managers
        nodejs_latest
        bun
        deno
        pnpm
        aube
        python314
        uv
        pipx
        python3Packages.pip-tools
        gnumake
        cmake
        pkgsCross.arm-embedded.buildPackages.binutils

        # language servers
        typescript
        typescript-language-server
        bash-language-server
        vscode-langservers-extracted
        yaml-language-server
        ansible-language-server
        python3Packages.python-lsp-server
        gopls

        # linters, formatters, hooks
        black
        yamllint
        ansible-lint
        gitleaks
        prek # pre-commit hooks (Rust rewrite of pre-commit)
        taplo

        # tools
        ast-grep # structural search and the repo's architecture rules (sgconfig.yml)
        ansible
        android-tools # adb and fastboot on Linux and macOS
        (lib.getBin libgit2) # git2 CLI; libraries for projects belong in their devShell
        repomix
        (lib.lowPrio wrangler) # bundles its own node_modules/typescript
      ];
    };
}
