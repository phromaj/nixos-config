# OpenCode (V2). Home Manager sets defaults for each launch; provider keys come
# from the environment (`env` of each provider). Plugins: the status line
# (scripts/opencode/). Rex layers its integration overlay at build time.
{
  flake.modules.homeManager.opencode-cloudflare = {
    programs.opencode.settings.mcp.servers.cloudflare = {
      type = "remote";
      url = "https://mcp.cloudflare.com/mcp";
    };
  };

  # browse (opencode.ai/product/browse): drives the real browser (Helium)
  # through its extension. The extension's pairing stays local (~/.config/browse);
  # the package turns off self-updates, it follows llm-agents.
  flake.modules.homeManager.opencode-browse =
    { lib, pkgs, ... }:
    let
      browse = pkgs.agents.opencode-browse;
    in
    {
      home.packages = [ browse ];
      programs.opencode.settings.mcp.servers.browse = {
        type = "local";
        command = [
          (lib.getExe browse)
          "mcp"
        ];
      };
    };

  flake.modules.homeManager.opencode =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      json = pkgs.formats.json { };
      v2 = pkgs.agents.opencode2;
      # llm-agents names the stable V2 binary opencode2; expose only opencode,
      # with its (static) fish completions.
      opencode = pkgs.runCommand "opencode-${v2.version}" { } ''
        mkdir -p $out/bin $out/share/fish/vendor_completions.d
        ln -s ${lib.getExe v2} $out/bin/opencode
        HOME=$TMPDIR $out/bin/opencode --completions fish \
          > $out/share/fish/vendor_completions.d/opencode.fish
      '';
      # 0.3.0 snapshots the focused editor when its keymap layer mounts. OpenCode
      # replaces that editor on navigation, leaving the accept binding unreachable.
      nextPrompt = pkgs.applyPatches {
        name = "opencode-next-prompt-0.3.0-fixed";
        src = pkgs.fetchzip {
          name = "opencode-next-prompt-0.3.0-source";
          url = "https://registry.npmjs.org/opencode-next-prompt/-/opencode-next-prompt-0.3.0.tgz";
          hash = "sha256-w5HMyaXSharbj4HQIjFDOSTATcYvYMIvsdXigAlecpo=";
        };
        patches = [ ../../scripts/opencode/next-prompt-focus.patch ];
        nativeBuildInputs = [ pkgs.nodejs ];
        postPatch = ''
          node ${../../scripts/opencode/test-next-prompt.js} dist/index.js
        '';
      };
    in
    {
      options.programs.opencode-quota.settings = lib.mkOption {
        inherit (json) type;
        default = { };
        description = "opencode-quota plugin settings (opencode-quota/settings.jsonc).";
      };

      config = {
        programs.opencode = {
          enable = true;
          package = opencode;
          settings = {
            compaction = {
              auto = true;
              buffer = "15%";
              keep = {
                tokens = 20000;
              };
            };
            experimental = {
              background_compaction = true;
            };
            websearch = {
              provider = "exa";
            };
            plugins = [ "@slkiser/opencode-quota@6.2.2" ];
            # Allow everything, including the `.env` reads OpenCode asks about
            # by default (docs/permissions).
            permissions = [
              {
                action = "*";
                resource = "*";
                effect = "allow";
              }
            ];
          };
        };
        home.packages = [
          (config.agentSettings.wrapBin {
            name = "opencode";
            exe = "${opencode}/bin/opencode";
          })
        ];
        home.shellAliases.oc = "opencode";

        programs.opencode-quota.settings = {
          statusLine.show = false;
          system.exportFile = true;
          toast.show = false;
        };

        agentSettings.files.opencode = [
          "${config.home.homeDirectory}/.config/opencode/opencode.json"
          "${config.home.homeDirectory}/.config/opencode/cli.json"
          "${config.home.homeDirectory}/.config/opencode/opencode-quota/settings.jsonc"
        ];

        xdg.configFile = {
          # fish ships an OpenShift `oc.fish` that sources `oc completion fish`;
          # with the alias that runs OpenCode. Shadow it with OpenCode's completions.
          "fish/completions/oc.fish".text = ''
            complete -c oc -w opencode
          '';
          "opencode/opencode-quota/settings.jsonc".source =
            json.generate "opencode-quota-settings.jsonc" config.programs.opencode-quota.settings;
          "opencode/cli.json".source = config.agentSettings.mergeJson {
            name = "opencode-cli.json";
            overlays = config.agentSettings.overlays.opencode or [ ];
            concatArrays = [ "plugins" ];
            base = {
              "$schema" = "https://opencode.ai/v2/cli.json";
              session.sidebar = "hide";
              tabs.mode = "off";
              # Picked in the app on macbook: managed here.
              theme.name = "opencode";
              plugins = [
                {
                  package = "${nextPrompt}";
                  options = {
                    model = "openai/gpt-6-luna";
                    acceptKey = "tab";
                  };
                }
              ];
            };
          };
          # OpenCode loads every script and folder in its plugins/ folder.
          "opencode/plugins/statusline".source = ../../scripts/opencode/statusline;
        };
      };
    };
}
