# Mac maintenance: daily update from GitHub, weekly Homebrew upgrades.
{ inputs, ... }:
{
  flake.modules.darwin.macbook =
    { lib, pkgs, ... }:
    let
      # Determinate Nix pinned by flake.lock (bumped on Sundays with nixpkgs):
      # on macOS, Nix itself lives outside the system closure (Determinate.pkg),
      # so the daily upgrade aligns it with the version the servers run.
      nixVersion = inputs.determinate.packages.${pkgs.stdenv.hostPlatform.system}.default.version;
      dir = "/etc/nix-config";
      key = "${dir}/deploy_ed25519";
      ref = "git+ssh://git@github.com/example/nix-config?ref=validated#macbook";
      # Public taps don't need the macOS keychain. In a background job,
      # a credential helper can wait forever for a GUI interaction.
      brewGit = pkgs.writeShellScript "brew-git-noninteractive" ''
        export GIT_TERMINAL_PROMPT=0
        export GIT_ASKPASS=/usr/bin/false
        exec ${lib.getExe pkgs.git} -c credential.helper= -c core.askPass=/usr/bin/false "$@"
      '';

      # The daemons run these scripts through /run/current-system, a path that
      # never changes: their plists stay identical, so an activation never
      # reloads (and kills) a daemon in the middle of its own run, as the
      # upgrade did whenever its script changed (activation cut short).
      stable = name: "/run/current-system/sw/bin/${name}";
      upgrade = pkgs.writeShellScriptBin "nix-config-upgrade" ''
        set -eu
        export PATH=/run/current-system/sw/bin:/usr/bin:/bin:/usr/sbin:/sbin
        export GIT_SSH_COMMAND="ssh -i ${key} -o IdentitiesOnly=yes"
        echo "== $(date)"
        darwin-rebuild switch --refresh --flake '${ref}'
        # From the generation just activated, not from this (older) script.
        ${stable "nix-config-determinate-sync"}
        echo "== done $(date)"
      '';
      determinateSync = pkgs.writeShellScriptBin "nix-config-determinate-sync" ''
        set -eu
        # The daemon's line only: the output also names the latest release.
        if ! /usr/local/bin/determinate-nixd version 2>&1 \
          | grep -qxF 'Determinate Nixd daemon version: ${nixVersion}'; then
          echo "Determinate Nix -> ${nixVersion}"
          /usr/local/bin/determinate-nixd upgrade --version 'v${nixVersion}'
        fi
      '';
      brewUpgrade = pkgs.writeShellScriptBin "nix-config-homebrew-upgrade" ''
        set -eu
        export PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin
        echo "== $(date)"
        uid=$(/usr/bin/id -u alice)
        gid=$(/usr/bin/id -g alice)
        # Homebrew runs as alice; stdin closed to avoid waiting on sudo.
        brew() {
          /usr/bin/sudo -H -u alice /usr/bin/env \
            HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_GIT=${brewGit} CI=1 \
            ${lib.getExe' pkgs.coreutils "timeout"} 30m /opt/homebrew/bin/brew "$@" </dev/null
        }
        # The job often starts in a dark wake (Mac asleep on battery) and
        # downloads get cut: try again later, then judge by what is left.
        retry() {
          for attempt in 1 2 3; do
            "$@" && return 0
            [ "$attempt" -eq 3 ] || { echo "-- attempt $attempt failed: $*; retrying in 10 min"; sleep 600; }
          done
          return 1
        }
        mas() {
          # mas 6 needs root privileges, but App Store XPC services belong to
          # the user's bootstrap session. Without asuser the system daemon hangs.
          /bin/launchctl asuser "$uid" \
            /usr/bin/env SUDO_USER=alice SUDO_UID="$uid" \
            SUDO_GID="$gid" MAS_NO_AUTO_INDEX=1 \
            ${lib.getExe' pkgs.coreutils "timeout"} 30m ${lib.getExe pkgs.mas} "$@" </dev/null
        }
        result=0
        retry brew update || result=1
        retry brew upgrade --formula || true
        # Apps keep their own updaters (fastest path). Without --greedy, Homebrew
        # reads the installed bundle version: it skips auto_updates casks that
        # already updated themselves and catches up those whose updater lags,
        # plus casks without an updater.
        retry brew upgrade --cask || true
        retry mas upgrade || true
        # A transient error that a retry fixed is not a failure: only what is
        # still outdated (or could not be checked) needs Alice.
        left=$(brew outdated --quiet && mas outdated) || left="(could not list outdated packages)"
        if [ -n "$left" ]; then
          echo "-- still outdated:"
          echo "$left"
          result=1
        fi
        echo "== done $(date) (exit $result)"
        if [ "$result" -ne 0 ]; then
          echo 'Some applications need manual action; see this log.' >&2
          # Notification in alice's GUI session (skipped if nobody is logged in).
          /bin/launchctl asuser "$uid" /usr/bin/sudo -u alice /usr/bin/osascript -e \
            'display notification "See /var/log/nix-config-homebrew-upgrade.log" with title "Homebrew upgrade failed"' \
            || true
        fi
        exit "$result"
      '';

      # Updating an app in place needs App Management, which macOS grants only
      # to code Alice allowed once in System Settings: the Nix bash changes
      # with every update and cannot even ask. Denied, Homebrew deletes and
      # reinstalls each app (losing some of its settings) and macOS warns.
      # So the weekly job runs under a small app with a stable identity, that
      # starts the script and waits for it (macOS holds that first process
      # responsible); it is rewritten only when its own source changes.
      runnerApp = "/usr/local/libexec/nix-config/NixHomebrewUpgrade.app";
      runnerExe = "${runnerApp}/Contents/MacOS/nix-homebrew-upgrade";
      runnerSource = ''
        #include <errno.h>
        #include <spawn.h>
        #include <sys/wait.h>
        extern char **environ;
        int main(void) {
          char *const argv[] = {"nix-config-homebrew-upgrade", 0};
          pid_t pid;
          int status;
          if (posix_spawn(&pid, "${stable "nix-config-homebrew-upgrade"}", 0, 0, argv, environ) != 0)
            return 127;
          while (waitpid(pid, &status, 0) < 0)
            if (errno != EINTR) return 127;
          return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
        }
      '';
      runnerPlist = lib.generators.toPlist { escape = true; } {
        CFBundleExecutable = "nix-homebrew-upgrade";
        CFBundleIdentifier = "org.nixos.nix-config-homebrew-upgrade";
        CFBundleName = "Nix Homebrew Upgrade";
        CFBundlePackageType = "APPL";
        LSBackgroundOnly = true;
      };
      runnerStamp = builtins.hashString "sha256" (runnerSource + runnerPlist);
      runnerBin = pkgs.runCommandCC "nix-homebrew-upgrade-runner" {
        source = runnerSource;
        passAsFile = [ "source" ];
      } "$CC -O2 -Wall -Werror -x c -o $out $sourcePath";
    in
    {
      # Nix store cleanup: modules/services/gc.nix.

      environment.systemPackages = [
        upgrade
        determinateSync
        brewUpgrade
      ];

      # The repo is private: root reads it with a dedicated key, registered as a
      # read-only deploy key on GitHub (same approach as the NUC).
      # Created on the first run if missing.
      system.activationScripts.postActivation.text = ''
        mkdir -p ${dir} && chmod 755 ${dir}
        if [ ! -f ${key} ]; then
          /usr/bin/ssh-keygen -q -t ed25519 -N "" -C "macbook nix-config deploy" -f ${key}
          echo "nix-config: new deploy key ${key}.pub to add on GitHub" >&2
        fi

        app=${runnerApp}
        if [ "$(cat $app/Contents/Resources/stamp 2>/dev/null)" != ${runnerStamp} ]; then
          rm -rf $app
          mkdir -p $app/Contents/MacOS $app/Contents/Resources
          install -m 755 ${runnerBin} ${runnerExe}
          cp ${pkgs.writeText "Info.plist" runnerPlist} $app/Contents/Info.plist
          echo ${runnerStamp} > $app/Contents/Resources/stamp
          /usr/bin/codesign --force --sign - $app
          echo "nix-config: allow $app in System Settings > Privacy & Security > App Management" >&2
        fi
      '';

      # Every day at 8:00 (Mac awake; caught up on wake if asleep): applies the
      # latest validated version of the repo. CI refreshes its flake.lock (agents
      # daily, everything else weekly) after the native builds. An activation can partially fail.
      launchd.daemons.nix-config-upgrade.command = stable "nix-config-upgrade";
      launchd.daemons.nix-config-upgrade.serviceConfig = {
        StartCalendarInterval = [
          {
            Hour = 8;
            Minute = 0;
          }
        ];
        StandardOutPath = "/var/log/nix-config-upgrade.log";
        StandardErrorPath = "/var/log/nix-config-upgrade.log";
      };
      launchd.daemons.nix-config-homebrew-upgrade = {
        command = runnerExe;
        serviceConfig = {
          StartCalendarInterval = [
            {
              Weekday = 0;
              Hour = 8;
              Minute = 15;
            }
          ];
          StandardOutPath = "/var/log/nix-config-homebrew-upgrade.log";
          StandardErrorPath = "/var/log/nix-config-homebrew-upgrade.log";
          ProcessType = "Background";
        };
      };
    };
}
