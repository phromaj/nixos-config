# The native modules still generate every preference file. Keep their immutable
# outputs separate from the writable files the CLIs replace, including by rename.
{
  flake.modules.homeManager.agent-settings =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      home = config.home.homeDirectory;
      defaults = ".config/nix-config/agent-defaults";
      relative = lib.removePrefix "${home}/";
      files = lib.mapAttrs (_: map relative) config.agentSettings.files;
      runner = "${lib.getExe pkgs.python3} ${../../scripts/agents/session-settings.py}";
      trustScript = "${../../scripts/agents/codex-trust-hooks.py}";
      json = pkgs.formats.json { };
      codexTrustFlag =
        lib.optionalString (config.agentSettings.codexExe != null)
          "--codex-trust ${lib.escapeShellArg trustScript} --codex-exe ${lib.escapeShellArg config.agentSettings.codexExe}";
      mergeJson =
        {
          name,
          base ? { },
          overlays ? [ ],
          concatArrays ? [ ],
          mergeHooks ? true,
        }:
        let
          baseFile = json.generate "${name}-base.json" base;
          arrayExpr = lib.concatMapStrings (
            key: " | .${key} = ((($overlays | map(.${key} // [])) | add // []) + ($base.${key} // []))"
          ) concatArrays;
          hooksExpr = lib.optionalString mergeHooks ''
            | ([ $base.hooks ] + ($overlays | map(.hooks)) | map(. // {})) as $hookSources
            | (($hookSources | map(keys) | add // []) | unique) as $hookKeys
            | if ($hookKeys | length) > 0 then
                .hooks = ($hookKeys | map(. as $k | { ($k): ($hookSources | map(.[$k] // []) | add) }) | add)
              else
                .
              end
          '';
        in
        pkgs.runCommand name { nativeBuildInputs = [ pkgs.jq ]; } ''
          jq -s '
            .[0] as $base | .[1:] as $overlays |
            (reduce $overlays[] as $o ($base; . * $o))${arrayExpr}${hooksExpr}
          ' ${baseFile} ${lib.escapeShellArgs overlays} > "$out"
        '';
      wrapBin =
        {
          name,
          agent ? name,
          exe,
          extraArgs ? [ ],
          aliases ? [ ],
        }:
        let
          flags =
            lib.optional (agent == "codex") "--codex-trust ${lib.escapeShellArg trustScript}"
            ++ map (a: "--prepend ${lib.escapeShellArg a}") extraArgs;
          bin = pkgs.writeShellScriptBin name ''
            exec ${runner} ${lib.concatStringsSep " " flags} ${lib.escapeShellArg agent} ${lib.escapeShellArg exe} "$@"
          '';
        in
        lib.hiPrio (
          if aliases == [ ] then
            bin
          else
            pkgs.symlinkJoin {
              name = "${name}-wrapped";
              paths = [ bin ];
              postBuild = lib.concatMapStringsSep "\n" (a: "ln -s ${name} $out/bin/${a}") aliases;
            }
        );
    in
    {
      options.agentSettings = {
        files = lib.mkOption {
          type = lib.types.attrsOf (lib.types.listOf lib.types.str);
          default = { };
          description = "Home Manager home.file keys whose generated files become writable session defaults, per agent.";
        };
        codexExe = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          description = "Codex executable used to compute trusted_hash entries for immutable Nix-managed hooks.";
        };
        overlays = lib.mkOption {
          type = lib.types.attrsOf (lib.types.listOf (lib.types.either lib.types.path lib.types.str));
          default = { };
          description = "Extra JSON files merged into each agent's generated config at build time.";
        };
        mergeJson = lib.mkOption {
          type = lib.types.functionTo lib.types.package;
          readOnly = true;
          default = mergeJson;
          description = "Merge base Nix JSON settings with optional integration overlays and hooks at build time.";
        };
        wrapBin = lib.mkOption {
          type = lib.types.functionTo lib.types.package;
          readOnly = true;
          default = wrapBin;
          description = "Wrap an agent CLI with writable session defaults.";
        };
      };

      config = {
        home.file =
          (lib.listToAttrs (
            map (
              path:
              lib.nameValuePair path {
                target = lib.mkForce "${defaults}/${relative path}";
              }
            ) (lib.concatLists (builtins.attrValues config.agentSettings.files))
          ))
          // {
            "${defaults}/files.json".text = builtins.toJSON files;
          };

        # Services and editors may start without the interactive launchers.
        home.activation.agentSettings = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
          run ${runner} ${codexTrustFlag} --activate
        '';
      };
    };
}
