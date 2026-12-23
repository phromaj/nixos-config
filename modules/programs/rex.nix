# Rex terminal multiplexer: macOS app preferences, Linux personal server +
# Tailscale Serve login server, Home Manager init.lua, and coding-agent
# skills/hooks generated at build time.
{ inputs, lib, ... }:
{
  # Unsandboxed macOS app preferences (~/Library/Preferences/com.superlogical.rex.plist).
  flake.modules.darwin.rex =
    { config, pkgs, ... }:
    let
      hosts = config.home-manager.users.alice.rex.hosts or [ ];
      hostsJson = (pkgs.formats.json { }).generate "rex-hosts.json" hosts;
    in
    {
      system.defaults.CustomUserPreferences."com.superlogical.rex" = {
        # Disable automatic minimum-contrast remapping so Starship and ANSI colors
        # render verbatim (matching Ghostty's default minimum-contrast = 1).
        "Workspace.terminalImproveTextContrast" = false;
        "Workspace.terminalUseThemePalette" = false;
        # Appearance and terminal preferences.
        "Workspace.darkThemeID" = "merino-dark";
        "Workspace.lightThemeID" = "merino-light";
        "Workspace.interfaceStyle" = "useTheme";
        "Workspace.tabStyle" = "vertical";
        "Workspace.tabIconTintMode" = "off";
        "Workspace.sidebarPosition" = "left";
        "Workspace.terminalCursorStyle" = "bar";
        "Workspace.terminalFontName" = "MartianMono Nerd Font";
        "Workspace.terminalFontPointSize" = 12;
        "Workspace.terminalFontStyle" = "Medium";
        # Server and coding-agent integration settings.
        # Sessionizer looks up projects by their directory name.
        "rex.agents.names-sessions" = false;
        "rex.server.automatic-restart-enabled" = true;
        "rex.server.run-mode" = "bundled";
        "rex.server.tailnet-enabled" = true;
        "rex.server.tailnet-hostname" = "macbook-rex";
        SUAutomaticallyUpdate = true;
        SUEnableAutomaticChecks = true;
      };

      # RexSync.servers is stored as binary NSData (UTF-8 JSON) in macOS
      # UserDefaults, which CustomUserPreferences cannot encode as <data>.
      # Run inside alice's Aqua session (like nix-darwin's userDefaults) so
      # cfprefsd receives the write.
      system.activationScripts.postActivation.text = lib.mkIf (hosts != [ ]) (
        lib.mkAfter ''
          /bin/launchctl asuser "$(/usr/bin/id -u -- alice)" /usr/bin/sudo --user=alice -- \
            ${lib.getExe pkgs.python3} ${../../scripts/agents/rex-sync-hosts.py} ${hostsJson}
        ''
      );
    };

  flake.modules.nixos.rex =
    { config, ... }:
    {
      imports = [ inputs.rex.nixosModules.default ];

      users.users.alice.linger = true;
      # Rex for iOS requires the non-EtM SHA-256 MAC after the NixOS defaults.
      services.openssh.settings.Macs = lib.mkOptionDefault (lib.mkAfter [ "hmac-sha2-256" ]);

      # Expose alice's personal Rex server over Tailscale Serve HTTPS (port 7297)
      # on machines with Tailscale (homeserver, vps).
      services.rex.loginServer = lib.mkIf config.services.tailscale.enable {
        enable = true;
        tailscaleServe.enable = true;
        accounts.alice.principals = [ "tailscale:alice@example.com" ];
        defaults."tailscale:alice@example.com" = "alice";
      };

      home-manager.users.alice = {
        services.rex.enable = true;

        # Let the upstream module add the xterm-rex fallback when SSHing out.
        programs.ssh = {
          enable = true;
          enableDefaultConfig = false;
        };
      };
    };

  flake.modules.homeManager.rex =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (pkgs.stdenv.hostPlatform) isDarwin;
      rexPkg = inputs.rex.packages.${pkgs.stdenv.hostPlatform.system}.default;
      sessionizer = pkgs.fetchFromGitHub {
        owner = "haxybaxy";
        repo = "rex-sessionizer";
        rev = "de86ecd09e8d8d5e716d7cc218327fca7b8ee140";
        hash = "sha256-OKwiHKvoTQlFIY8IdlK/yFWjla5/iJElHdx+/X52ZAE=";
      };
      agents =
        lib.optional config.programs.claude-code.enable "claude"
        ++ lib.optional config.programs.codex.enable "codex"
        ++ lib.optional config.programs.opencode.enable "opencode"
        ++ lib.optional config.programs.pi-coding-agent.enable "pi";
      assets = {
        claude = [ ".claude/skills/rex/SKILL.md" ];
        codex = [ ".agents/skills/rex/SKILL.md" ];
        opencode = [ ".agents/skills/rex/SKILL.md" ];
        pi = [ ".agents/skills/rex/SKILL.md" ];
      };
      agentFlags = lib.concatMapStringsSep " " (agent: "--agent ${lib.escapeShellArg agent}") agents;
      generated =
        pkgs.runCommand "rex-integrations-${rexPkg.version}"
          {
            nativeBuildInputs = [ rexPkg ];
          }
          ''
            export HOME="$out"
            export CODEX_HOME="$HOME/.codex"
            export CLAUDE_CONFIG_DIR="$HOME/.claude"
            export XDG_CONFIG_HOME="$HOME/.config"
            export PI_CODING_AGENT_DIR="$HOME/.pi/agent"
            mkdir -p "$HOME/.claude" "$HOME/.codex" "$HOME/.agents/skills" "$XDG_CONFIG_HOME/opencode" "$HOME/.pi/agent"
            rex skill setup --session-naming=${lib.boolToString (!isDarwin)} ${agentFlags}
          '';
      luaString = s: builtins.toJSON s;
      renderHostLua = h: ''
        rex.host({
          label = ${luaString h.label},
          icon = ${luaString h.icon},
          endpoints = { ${lib.concatMapStringsSep ", " luaString h.endpoints} },
        })
      '';
      hostsLua = lib.concatMapStringsSep "\n" renderHostLua config.rex.hosts;
    in
    {
      imports = [ inputs.rex.homeManagerModules.default ];

      options.rex.hosts = lib.mkOption {
        type = lib.types.listOf (
          lib.types.submodule {
            options = {
              id = lib.mkOption {
                type = lib.types.str;
                description = "Stable UUID used by Rex.app's RexSync.servers store.";
              };
              label = lib.mkOption {
                type = lib.types.str;
                description = "Host display name and CLI label.";
              };
              icon = lib.mkOption {
                type = lib.types.str;
                default = "globe";
                description = "SF Symbol name shown next to the host.";
              };
              endpoints = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                description = "Ordered list of endpoints (HTTPS Tailscale, SSH) tried in turn.";
              };
            };
          }
        );
        default = [ ];
        description = "Remote Rex hosts declared in init.lua and synced into Rex.app on macOS.";
      };

      config = {
        programs.rex = {
          enable = true;
          package = lib.mkIf isDarwin null; # Homebrew cask (homebrew.nix) on macOS
          config =
            lib.optionalString isDarwin ''
              -- Keep cmd+k for the built-in session switcher.
              require("rex-sessionizer").setup({
                work_dir = "~/Developer",
                picker = "native",
              })
              rex.bind("cmd+shift+o", "sessionizer")
            ''
            + lib.optionalString (config.rex.hosts != [ ]) ("\n" + hostsLua);
        };

        xdg.configFile."rex/rex-sessionizer" = lib.mkIf isDarwin {
          source = sessionizer;
        };

        home.file = lib.genAttrs (lib.unique (lib.concatMap (agent: assets.${agent}) agents)) (path: {
          source = "${generated}/${path}";
        });

        agentSettings.overlays = {
          claude = lib.mkIf config.programs.claude-code.enable [ "${generated}/.claude/settings.json" ];
          codex = lib.mkIf config.programs.codex.enable [ "${generated}/.codex/hooks.json" ];
        };
      };
    };
}
