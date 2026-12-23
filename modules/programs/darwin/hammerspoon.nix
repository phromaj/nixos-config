# Hammerspoon (Mac): Hyper + key opens or hides an app (init.lua). The app
# comes from Homebrew and is started by launchd (macbook launchd.nix).
{
  flake.modules.darwin.hammerspoon.system.defaults.CustomUserPreferences."org.hammerspoon.Hammerspoon" =
    {
      MJConfigFile = "~/.config/hammerspoon/init.lua";
      MJShowDockIconKey = false;
      MJShowMenuIconKey = false;
      HSUploadCrashData = false;
      SUEnableAutomaticChecks = true;
    };

  flake.modules.homeManager.hammerspoon.xdg.configFile."hammerspoon/init.lua".text = ''
    -- Hammerspoon (macbook): Hyper + key opens an app, or hides it when it is
    -- already in front. Hyper (cmd+ctrl+option+shift) comes from Hyperkey on
    -- Caps Lock. Hyper + arrows stay free: they tile windows (darwin-configuration.nix).
    local hyper = { "cmd", "ctrl", "alt", "shift" }

    -- launchd starts Hammerspoon (macbook launchd.nix): no Login Items entry of its own,
    -- which it adds on first launch.
    hs.autoLaunch(false)

    local apps = {
      ["return"] = "com.superlogical.rex", -- terminal
      b = "net.imput.helium", -- browser
      f = "com.apple.finder",
      p = "com.apple.Preview",
      s = "com.apple.systempreferences", -- System Settings
      e = "com.coteditor.CotEditor", -- editor
    }

    for key, bundleID in pairs(apps) do
      hs.hotkey.bind(hyper, key, function()
        local front = hs.application.frontmostApplication()
        if front and front:bundleID() == bundleID then
          front:hide()
        else
          hs.application.launchOrFocusByBundleID(bundleID)
        end
      end)
    end

    -- Reload when Home Manager replaces this file, or with Hyper + R.
    -- Global so the watcher is not garbage-collected.
    configWatcher = hs.pathwatcher.new(os.getenv("HOME") .. "/.config/hammerspoon/", hs.reload):start()
    hs.hotkey.bind(hyper, "r", hs.reload)
  '';
}
