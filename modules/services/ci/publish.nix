# Dependency updates and publishing to validated, done by the NUC.
# Woodpecker (on vps, exposed to the Internet) only checks commits and holds
# no write access to GitHub; the write deploy key and the Woodpecker token live
# here (GITHUB_WRITE_KEY, WOODPECKER_TOKEN in modules/hosts/nixos/homeserver/secrets.yaml).
# A failed job, or a main commit Woodpecker rejects, alerts on Telegram: without
# it, a rejected nightly update leaves validated (and the deployments) behind silently.
{ config, lib, ... }:
let
  servers = lib.attrNames (
    lib.filterAttrs (_: system: system.options ? deploy) config.flake.nixosConfigurations
  );
in
{
  flake.modules.nixos.ci-publish =
    { config, pkgs, ... }:
    let
      secret = name: config.sops.secrets.${name}.path;
      baseEnv = {
        REMOTE = "git@github.com:example/nix-config.git";
        # -F /dev/null: skip the system github.com entry (read-only host key).
        GIT_SSH_COMMAND = "ssh -F /dev/null -i ${secret "GITHUB_WRITE_KEY"} -o IdentitiesOnly=yes -o BatchMode=yes -o UserKnownHostsFile=/etc/ssh/ssh_known_hosts";
      };
      baseInputs = with pkgs; [
        coreutils
        git
        jq
        openssh
      ];
      job =
        {
          name,
          text,
          extraEnv ? { },
          extraInputs ? [ ],
        }:
        let
          script = pkgs.writeShellApplication {
            inherit name text;
            runtimeInputs = baseInputs ++ extraInputs;
          };
        in
        {
          description = name;
          environment = baseEnv // extraEnv;
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          onFailure = [ "telegram-alert@%n.service" ];
          serviceConfig = {
            Type = "oneshot";
            StateDirectory = "nix-config-publish";
            ExecStart = lib.getExe script;
          };
        };
    in
    {
      systemd.services.nix-config-update-locks = job {
        name = "nix-config-update-locks";
        extraEnv.SERVERS = lib.concatStringsSep " " servers;
        # Determinate Nix, which knows the settings of /etc/nix/nix.conf.
        extraInputs = [
          config.nix.package
          (pkgs.nix-update.override { nix = config.nix.package; })
          pkgs.gnugrep
          pkgs.gnused
        ];
        text =
          builtins.readFile ../../../scripts/ci/nix-uncached.sh
          + builtins.readFile ../../../scripts/ci/update-locks.sh;
      };
      systemd.timers.nix-config-update-locks = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "02:00";
          Persistent = true;
        };
      };

      systemd.services.nix-config-publish =
        job {
          name = "nix-config-publish";
          extraEnv.WOODPECKER_TOKEN = secret "WOODPECKER_TOKEN";
          extraInputs = [ pkgs.curl ];
          text = ''
            # Promote main to validated once Woodpecker has checked that exact commit.
            # Runs on the NUC, which alone holds the write key: the CI server only checks.
            repo=/var/lib/nix-config-publish/repo.git
            [ -d "$repo" ] || git init -q --bare "$repo"
            git -C "$repo" fetch -q "$REMOTE" +refs/heads/main:refs/heads/main +refs/heads/validated:refs/heads/validated
            main=$(git -C "$repo" rev-parse main)
            validated=$(git -C "$repo" rev-parse validated)
            [ "$main" != "$validated" ] || exit 0
            if ! git -C "$repo" merge-base --is-ancestor "$validated" "$main"; then
              echo "validated is not an ancestor of main: not published" >&2
              exit 1
            fi
            status=$(curl -fsS --max-time 30 --retry 3 --retry-all-errors -H "Authorization: Bearer $(cat "$WOODPECKER_TOKEN")" \
              "https://woodpecker.example.com/api/repos/1/pipelines?branch=main" |
              jq -r --arg c "$main" '
                [.[] | select(.commit == $c and (.event == "push" or .event == "manual"))]
                | if any(.status == "success") then "success"
                  elif length == 0 then "none"
                  else .[0].status end')
            case "$status" in
              success)
                git -C "$repo" push -q "$REMOTE" "$main:refs/heads/validated"
                echo "validated -> ''${main:0:7}"
                ;;
              none | created | pending | running) echo "waiting for Woodpecker on ''${main:0:7} ($status)" ;;
              *)
                echo "Woodpecker: $status on ''${main:0:7}, not published"
                # Fail, hence alert, once per rejected commit, not every five minutes.
                rejected=/var/lib/nix-config-publish/rejected
                [ "$(cat "$rejected" 2>/dev/null || true)" != "$main" ] || exit 0
                echo "$main" >"$rejected"
                exit 1
                ;;
            esac
          '';
        }
        // {
          startAt = "*:0/5";
        };
    };
}
