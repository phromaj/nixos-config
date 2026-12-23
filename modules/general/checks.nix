# Repository checks, run by Woodpecker on the NUC (`ci` aggregates them).
# - deployment-and-settings: tests/, including the repository invariants of
#   AGENTS.md (tests/test_repository.py).
# - agent-settings: native agent configuration and Rex integration smoke tests.
# - lint: the architecture rules (ast-grep: sgconfig.yml, lint/rules/ and their
#   cases in lint/rule-tests/), nixfmt, statix (statix.toml), deadnix,
#   shellcheck (.shellcheckrc) and gitleaks.
{ config, inputs, ... }:
let
  flakeConfig = config;
in
{
  perSystem =
    {
      config,
      pkgs,
      system,
      ...
    }:
    let
      repo = ../..;
      # Test native agent files on a host of the check's own architecture.
      host =
        if pkgs.stdenv.hostPlatform.isDarwin then
          flakeConfig.flake.darwinConfigurations.macbook
        else if system == "aarch64-linux" then
          flakeConfig.flake.nixosConfigurations.vps
        else
          flakeConfig.flake.nixosConfigurations.homeserver;
      home = host.config.home-manager.users.alice;
      macbookConfig = flakeConfig.flake.darwinConfigurations.macbook.config;
      enabledFiles = builtins.filter (file: file.enable) (builtins.attrValues home.home.file);
      defaultPrefix = ".config/nix-config/agent-defaults/";
      agentPrefixes = [
        defaultPrefix
        ".agents/skills/rex/"
        ".claude/"
        ".codex/"
        ".copilot/"
        ".gemini/"
        ".pi/"
        ".config/opencode/"
      ];
      collectAgentFiles =
        hm:
        builtins.listToAttrs (
          map (file: pkgs.lib.nameValuePair file.target "${file.source}") (
            builtins.filter (
              file:
              file.enable
              && file.source != null
              && pkgs.lib.any (prefix: pkgs.lib.hasPrefix prefix file.target) agentPrefixes
              && !pkgs.lib.pathIsDirectory file.source
            ) (builtins.attrValues hm.home.file)
          )
        );
      agentFixture = (pkgs.formats.json { }).generate "agent-settings-test.json" {
        homeDirectory = home.home.homeDirectory;
        files = collectAgentFiles home;
        managedTargets = map (file: file.target) enabledFiles;
        runner = ../../scripts/agents/session-settings.py;
        codexSettings = home.programs.codex.settings;
        copilotSettings = home.programs.github-copilot-cli.settings;
        hostRexEnabled = home.programs.rex.enable or false;
        macbookRexPrefs = macbookConfig.system.defaults.CustomUserPreferences."com.superlogical.rex";
        binaries = {
          rex = pkgs.lib.getExe inputs.rex.packages.${system}.default;
          codex = pkgs.lib.getExe home.programs.codex.package;
          copilot = pkgs.lib.getExe home.programs.github-copilot-cli.package;
          pi = pkgs.lib.getExe host.pkgs.agents.pi;
        };
      };
      web = flakeConfig.flake.nixosConfigurations.vps.config;
      webFixture = (pkgs.formats.json { }).generate "web-routing-test.json" {
        caddy = web.webStack.caddyfile.text;
        services = web.webStack.services;
        smokeScript =
          builtins.unsafeDiscardStringContext
            (pkgs.lib.findFirst (p: p.name or "" == "web-stack-smoke") null web.environment.systemPackages)
            .text;
        portal = builtins.fromJSON web.environment.etc."web-stack/portal.json".text;
        beszel = {
          inherit (web.services.beszel.hub) dataDir;
          # Compare commands, without building Linux binaries on the Mac.
          ExecStart = builtins.unsafeDiscardStringContext web.systemd.services.beszel-hub.serviceConfig.ExecStart;
          ExecStartPre = map builtins.unsafeDiscardStringContext web.systemd.services.beszel-hub.serviceConfig.ExecStartPre;
        };
        woodpeckerAddress = web.services.woodpecker-server.environment.WOODPECKER_SERVER_ADDR;
      };
    in
    {
      packages.lint = pkgs.writeShellApplication {
        name = "lint";
        runtimeInputs = with pkgs; [
          ast-grep
          nixfmt
          statix
          deadnix
          shellcheck
          gitleaks
          findutils
          gitMinimal
        ];
        text = builtins.readFile ../../scripts/ci/lint.sh;
      };

      checks.deployment-and-settings =
        pkgs.runCommand "deployment-and-settings-tests"
          {
            nativeBuildInputs = [
              pkgs.python3
              pkgs.bash
              pkgs.coreutils
              pkgs.gnused
              pkgs.git
              pkgs.jq
            ]
            ++ pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.util-linux ];
            TEST_REPO = repo;
            WEB_ROUTING_FIXTURE = webFixture;
          }
          ''
            python -m unittest discover -s ${../../tests} -v
            touch "$out"
          '';

      checks.lint =
        pkgs.runCommand "lint"
          {
            nativeBuildInputs = [ config.packages.lint ];
          }
          ''
            cd ${repo}
            lint all
            touch "$out"
          '';

      checks.agent-settings =
        pkgs.runCommand "native-agent-settings-tests"
          {
            nativeBuildInputs = [
              pkgs.python3
              pkgs.bash
              pkgs.coreutils
            ];
            AGENT_SETTINGS_FIXTURE = agentFixture;
          }
          ''
            python ${../../tests/test_agent_settings.py} -v
            touch "$out"
          '';

      checks.ci = pkgs.linkFarmFromDrvs "ci" [
        config.checks.deployment-and-settings
        config.checks.lint
        config.checks.agent-settings
      ];
    };
}
