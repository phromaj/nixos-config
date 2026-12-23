# macOS settings and application preferences, sudo, local docs.
{
  flake.modules.darwin.macbook =
    { config, lib, ... }:
    let
      # Menu paths in NSUserKeyEquivalents are separated by ESC.
      esc = builtins.fromJSON ''"\u001b"'';
      # Unsandboxed domains reviewed safe for CustomUserPreferences: the root
      # upgrade daemon hits a TCC prompt and fails on ~/Library/Containers apps.
      unsandboxedPreferenceDomains = [
        "NSGlobalDomain"
        "com.apple.controlcenter"
        "com.apple.dock"
        "com.apple.finder"
        "com.apple.AppleMultitouchTrackpad"
        "com.knollsoft.Hyperkey"
        "com.superlogical.rex"
        "org.hammerspoon.Hammerspoon"
      ];
      unknownPreferenceDomains = lib.subtractLists unsandboxedPreferenceDomains (
        builtins.attrNames config.system.defaults.CustomUserPreferences
      );
    in
    {
      assertions = [
        {
          assertion = unknownPreferenceDomains == [ ];
          message = "CustomUserPreferences contains unreviewed domain(s): ${lib.concatStringsSep ", " unknownPreferenceDomains}. Never target sandboxed ~/Library/Containers apps (root upgrade daemon fails on TCC prompt); verify unsandboxed before adding to unsandboxedPreferenceDomains.";
        }
      ];
      # sudo with Touch ID (also inside tmux thanks to reattach)
      security.pam.services.sudo_local = {
        touchIdAuth = true;
        reattach = true;
      };

      # Re-authenticate for sudo only after 30 minutes (default: 5)
      security.sudo.extraConfig = ''
        Defaults timestamp_timeout=30
      '';

      # nix-darwin manual: built locally on every run, useless
      documentation.doc.enable = false;
      documentation.info.enable = false;
      documentation.man.enable = false;

      # nix-darwin has no per-power-source display timeout or Power Nap option.
      system.activationScripts.power.text = lib.mkAfter ''
        /usr/bin/pmset -a sleep 1 disksleep 10 powernap 1 lowpowermode 0
        /usr/bin/pmset -b displaysleep 2
        /usr/bin/pmset -c displaysleep 10
      '';

      system.defaults = {
        dock = {
          autohide = true;
          orientation = "right";
          persistent-apps = [
            "/Applications/Helium.app"
            "/Applications/Rex.app"
          ];
          show-recents = false;
          autohide-delay = 0.2;
          autohide-time-modifier = 0.5;
          tilesize = 56;
          magnification = true;
          largesize = 60;
          minimize-to-application = true;
          show-process-indicators = true;
          expose-group-apps = true;
          mru-spaces = false;
          # No hot corners (1 = disabled).
          wvous-tl-corner = 1;
          wvous-tr-corner = 1;
          wvous-bl-corner = 1;
          wvous-br-corner = 1;
        };

        finder = {
          FXPreferredViewStyle = "clmv"; # column view
          AppleShowAllFiles = true;
          _FXSortFoldersFirst = true;
          _FXShowPosixPathInTitle = true;
          FXRemoveOldTrashItems = true;
          ShowHardDrivesOnDesktop = false;
          ShowExternalHardDrivesOnDesktop = false;
          ShowRemovableMediaOnDesktop = false;
        };

        NSGlobalDomain = {
          _HIHideMenuBar = false;
          ApplePressAndHoldEnabled = false;
          InitialKeyRepeat = 15;
          KeyRepeat = 2;
          AppleShowAllExtensions = true;
          NSAutomaticCapitalizationEnabled = false;
          NSAutomaticDashSubstitutionEnabled = false;
          NSAutomaticPeriodSubstitutionEnabled = false;
          NSAutomaticQuoteSubstitutionEnabled = false;
          NSAutomaticSpellingCorrectionEnabled = false;
          "com.apple.swipescrolldirection" = true;
          "com.apple.trackpad.forceClick" = true;
          "com.apple.trackpad.scaling" = 1.0;
        };

        universalaccess = {
          # Disabled: macOS 27 WindowServer drops the Menubar window (on=nil)
          # on app switches when reduceTransparency is enabled.
          reduceTransparency = false;
          mouseDriverCursorSize = 1.1206504106521606;
        };

        WindowManager = {
          GloballyEnabled = false;
          StandardHideDesktopIcons = true;
          HideDesktop = true;
          StandardHideWidgets = true;
          StageManagerHideWidgets = true;
          EnableStandardClickToShowDesktop = false;
          EnableTiledWindowMargins = true;
        };

        menuExtraClock = {
          IsAnalog = false;
          ShowAMPM = true;
          ShowDate = 1;
          ShowDayOfWeek = false;
        };

        # App Store apps update themselves as soon as a release is out;
        # the weekly nix-config-homebrew-upgrade daemon also runs `mas upgrade`.
        CustomSystemPreferences."com.apple.commerce".AutoUpdate = true;

        ".GlobalPreferences"."com.apple.mouse.scaling" = 2.0;

        CustomUserPreferences = {
          NSGlobalDomain = {
            AppleAccentColor = -1;
            NSCloseAlwaysConfirmsChanges = true;
            WebAutomaticSpellingCorrectionEnabled = false;
            "com.apple.mouse.linear" = true;
            "com.apple.mouse.doubleClickThreshold" = 0.8;
            "com.apple.scrollwheel.scaling" = 0.5;
            "com.apple.sound.uiaudio.enabled" = 0;
            AppleMenuBarVisibleInFullscreen = false;
            SLSMenuBarUseBlurredAppearance = true;
            # Menu shortcuts in every app (@ = cmd, ~ = option, ^ = control,
            # $ = shift): Hyper + arrows tile the front window.
            NSUserKeyEquivalents = {
              "Hide Others" = "@~$h";
              "${esc}Window${esc}Fill" = "@~^$↑";
              "${esc}Window${esc}Move & Resize${esc}Left" = "@~^$←";
              "${esc}Window${esc}Move & Resize${esc}Right" = "@~^$→";
            };
          };
          "com.apple.controlcenter" = {
            AutoHideMenuBarOption = 2; # Hide in full screen only.
            "NSStatusItem Visible WiFi" = true;
            "NSStatusItem Visible Battery" = true;
            "NSStatusItem Visible Sound" = true;
            "NSStatusItem Visible ScreenMirroring" = false;
            "NSStatusItem Visible FocusModes" = false;
            "NSStatusItem Visible NowPlaying" = false;
          };
          "com.apple.dock".enterMissionControlByTopWindowDrag = false;
          "com.apple.finder".ShowRecentTags = false;
          # No native option for this one.
          "com.apple.AppleMultitouchTrackpad".TrackpadFiveFingerPinchGesture = 2;

          # Hyper (cmd+ctrl+option+shift) on Caps Lock, used by Hammerspoon
          # (modules/programs/darwin/hammerspoon.nix).
          "com.knollsoft.Hyperkey" = {
            applyToClick = 2;
            capsLockRemapped = 2;
            executeQuickHyperKey = 1;
            hideMenuBarIcon = true;
            hyperFlags = 1966080;
            keyRemap = 1;
            launchOnLogin = false; # started by launchd (launchd.nix)
            physicalKeycode = 57;
            quickHyperKeycode = 53;
          };

        };

        trackpad = {
          Clicking = true; # tap to click
          TrackpadThreeFingerDrag = true;
          TrackpadRightClick = true;
          FirstClickThreshold = 1;
          SecondClickThreshold = 1;
          ActuationStrength = 0;
          TrackpadThreeFingerTapGesture = 0;
          TrackpadMomentumScroll = true;
          TrackpadPinch = true;
          TrackpadRotate = true;
          TrackpadTwoFingerDoubleTapGesture = true;
          TrackpadTwoFingerFromRightEdgeSwipeGesture = 3;
          TrackpadThreeFingerHorizSwipeGesture = 0;
          TrackpadThreeFingerVertSwipeGesture = 0;
          TrackpadFourFingerHorizSwipeGesture = 2;
          TrackpadFourFingerVertSwipeGesture = 2;
          TrackpadFourFingerPinchGesture = 2;
        };
      };
    };
}
