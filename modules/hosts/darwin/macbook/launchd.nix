# Mac launchd services, with readable names in System Settings > Login
# Items. macOS shows the name of the first program launched: `/bin/sh` by default
# (nix-darwin and home-manager go through `sh -c "wait4path /nix/store && ..."`).
# Here each service defined through `command` automatically gets a small script
# outside /nix, named after the service, which still waits for /nix at boot.
#
# Apps opened at login are declared here too (loginApps) instead of in
# System Settings, so that list matches the repo. Their own "launch at login"
# setting must stay off.
{
  flake.modules.darwin.macbook =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      dir = "/usr/local/libexec/nix-launchd";
      # Agent name (shown in Login Items) -> app in /Applications
      loginApps = {
        amphetamine = "Amphetamine";
        bettercmdtab = "BetterCmdTab";
        hammerspoon = "Hammerspoon";
        hex = "Hex";
        hyperkey = "Hyperkey";
        thaw = "Thaw";
        tinycast = "Tinycast";
      };

      # The launcher path never changes, so the target is also recorded in the
      # plist: without it, nix-darwin would see an identical plist and never
      # reload a service whose command changed.
      wrap = lib.types.submodule (
        { name, config, ... }:
        lib.mkIf (config.command != "") {
          serviceConfig.ProgramArguments = lib.mkForce [ "${dir}/${name}" ];
          serviceConfig.EnvironmentVariables.NIX_LAUNCHD_TARGET = "${config.command}";
        }
      );

      # Rewritten only when changed: macOS treats a replaced executable as a new
      # background item and shows its "can run in the background" notification again.
      installSet =
        set:
        lib.concatStringsSep "\n" (
          lib.mapAttrsToList (
            name: service:
            let
              src = pkgs.writeText "nix-launchd-${name}" ''
                #!/bin/sh
                /bin/wait4path /nix/store && exec ${service.command}
              '';
            in
            "cmp -s ${src} ${dir}/${name} || install -m 755 ${src} ${dir}/${name}"
          ) (lib.filterAttrs (_: v: v.command != "") set)
        );
    in
    {
      options.launchd.daemons = lib.mkOption { type = lib.types.attrsOf wrap; };
      options.launchd.user.agents = lib.mkOption { type = lib.types.attrsOf wrap; };

      config = {
        # Opened through LaunchServices (-g: in the background), as macOS does.
        launchd.user.agents = lib.mapAttrs (_: app: {
          command = "/usr/bin/open -g ${lib.escapeShellArg "/Applications/${app}.app"}";
          serviceConfig.RunAtLoad = true;
        }) loginApps;

        # Launchers written before launchd reloads the services.
        system.activationScripts.preActivation.text = ''
          mkdir -p ${dir}
          ${installSet config.launchd.daemons}
          ${installSet config.launchd.user.agents}
        '';
      };
    };
}
