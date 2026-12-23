# Homebrew driven by nix-darwin: macOS apps, fonts, and macOS-only CLI tools
# missing from nixpkgs (Mole, openwith). Other CLI tools come from Nix,
# including mas (also provided to brew bundle by nix-darwin).
#
# cleanup = "uninstall": casks, formulae and taps missing from this file are
# uninstalled at activation, so the Mac matches the repo; their data in
# ~/Library is kept (unlike "zap"). Homebrew Bundle cannot uninstall App Store
# apps: remove them by hand after deleting their line.
#
# Homebrew refuses to load casks from third-party taps that are not trusted
# (cleanup then fails too): declare those taps with `trusted = true`.
{ inputs, ... }:
{
  flake.modules.darwin.macbook = {
    imports = [ inputs.nix-homebrew.darwinModules.nix-homebrew ];

    # Homebrew itself (existing install adopted as is)
    nix-homebrew = {
      enable = true;
      user = "alice";
      autoMigrate = true;
    };

    homebrew = {
      enable = true;
      onActivation = {
        # Daily agent activation: Homebrew versions kept.
        # The weekly nix-config-homebrew-upgrade daemon updates the packages.
        autoUpdate = false;
        upgrade = false;
        cleanup = "uninstall";
      };

      taps = [
        {
          name = "anomalyco/tap"; # Hex
          trusted = true;
        }
        "jmarette/tap" # openwith (default apps, applied by default-apps.nix)
      ];
      brews = [
        "jmarette/tap/openwith"
        "mole" # Mole cleaner (mo); nixpkgs.mole is an unrelated SSH tunnel tool
      ];

      casks = [
        "bettercmdtab"
        "coteditor"
        "firefox"
        "font-hack-nerd-font"
        "font-iosevka-term-nerd-font"
        "font-martian-mono-nerd-font"
        "font-sauce-code-pro-nerd-font"
        "hammerspoon"
        "google-chrome"
        "helium-browser"
        "anomalyco/tap/hex"
        "hyperkey"
        "iina"
        "imageoptim"
        "keka"
        "keyboardcleantool"
        "mac-mouse-fix"
        "maccy"
        "monitorcontrol"
        "orbstack"
        "pearcleaner"
        "rex-app"
        "rustdesk"
        "shottr"
        "tailscale-app"
        "thaw"
        "tinycast"
        "visual-studio-code"
        "zed"
      ];

      masApps = {
        "Amphetamine" = 937984704;
        "Pure Paste" = 1611378436;
        "Picview" = 6452016140;
      };
    };
  };
}
