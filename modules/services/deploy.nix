# Deployment on the NixOS servers: build first, then activate with a rollback
# armed for 180 s. A manual deployment is confirmed by hand; an automatic one
# asks the peer server to open a new SSH connection back and confirm it,
# proof that the network still works. Each server sets its `deploy` values
# (its configuration.nix).
{
  flake.modules.nixos.server =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.deploy;
      snapshot = pkgs.writeShellApplication {
        name = "nixos-deploy-snapshot";
        runtimeInputs = with pkgs; [
          btrfs-progs
          coreutils
          findutils
        ];
        text = ''
          paths=(${lib.escapeShellArgs cfg.snapshots}) keep=10 dest=/.snapshots
        ''
        + builtins.readFile ../../scripts/deploy/nixos-deploy-snapshot.sh;
      };
      # A new connection to the peer as alice, whose key the peer accepts.
      toPeer = lib.escapeShellArgs [
        (lib.getExe' pkgs.openssh "ssh")
        "-F"
        "/dev/null"
        "-o"
        "BatchMode=yes"
        "-o"
        "ConnectTimeout=5"
        "-o"
        "ControlMaster=no"
        "-o"
        "ControlPath=none"
        "-o"
        "StrictHostKeyChecking=yes"
        "-o"
        "UserKnownHostsFile=${pkgs.writeText "deploy-peer-known-hosts" "${cfg.peer.address} ${cfg.peer.hostKey}\n"}"
        "-o"
        "IdentitiesOnly=yes"
        "-i"
        "${config.users.users.alice.home}/.ssh/id_ed25519"
        "alice@${cfg.peer.address}"
        "/run/current-system/sw/bin/nixos-deploy-peer"
      ];
      # Run by nixos-deploy --auto (root): ask the peer to witness this deployment.
      askPeer = pkgs.writeShellApplication {
        name = "nixos-deploy-witness";
        runtimeInputs = with pkgs; [
          coreutils
          util-linux
        ];
        text = "exec runuser -u alice -- timeout 20 ${toPeer} witness";
      };
      deployBin = pkgs.writeShellApplication {
        name = "nixos-deploy";
        runtimeInputs = [
          config.nix.package
          snapshot
          askPeer
        ]
        ++ (with pkgs; [
          coreutils
          findutils
          git
          gnused
          openssh
          systemd
          util-linux
        ]);
        text = builtins.readFile ../../scripts/deploy/nixos-deploy.sh;
      };
      deploy = pkgs.symlinkJoin {
        name = "nixos-deploy";
        paths = [ deployBin ];
        postBuild = ''
          ln -s nixos-deploy $out/bin/nixos-deploy-confirm
          ln -s nixos-deploy $out/bin/nixos-deploy-rollback
        '';
      };
      # Forced command of the peer's key: `witness` opens a new connection
      # back so the peer confirms its own deployment; `confirm` confirms ours;
      # `deploy` runs the nightly upgrade now (validated only, no argument,
      # same peer confirmation, rollback and alert) and prints its log.
      # Over Tailscale SSH the key is not consulted: the arguments carry the verb.
      deployNow =
        if cfg.automatic then
          ''
            status=0
            /run/wrappers/bin/sudo systemctl start nixos-upgrade.service || status=$?
            run=$(systemctl show --property=InvocationID --value nixos-upgrade.service)
            /run/wrappers/bin/sudo journalctl --no-pager --output=cat _SYSTEMD_INVOCATION_ID="$run"
            exit "$status"
          ''
        else
          ''
            echo 'Deployments are paused here (deploy.automatic = false).' >&2
            exit 1
          '';
      peer = pkgs.writeShellApplication {
        name = "nixos-deploy-peer";
        runtimeInputs = [ config.systemd.package ];
        text = ''
          case "''${SSH_ORIGINAL_COMMAND:-$*}" in
            *witness) exec ${toPeer} confirm ;;
            *confirm) exec /run/wrappers/bin/sudo /run/current-system/sw/bin/nixos-deploy-confirm --auto ;;
            *deploy)
              ${deployNow}
              ;;
            *) echo 'usage: nixos-deploy-peer witness|confirm|deploy' >&2; exit 2 ;;
          esac
        '';
      };
    in
    {
      options.deploy = {
        automatic = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Whether scheduled deployments may run (false during a supervised data migration).";
        };
        snapshots = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = "btrfs data subvolumes snapshotted (read-only, under /.snapshots) before every activation.";
        };
        peer = {
          address = lib.mkOption {
            type = lib.types.str;
            description = "Tailscale address of the other server, which confirms this one's automatic deployments and vice versa.";
          };
          hostKey = lib.mkOption {
            type = lib.types.str;
            description = "Its SSH host key.";
          };
          key = lib.mkOption {
            type = lib.types.str;
            description = "Its alice SSH public key.";
          };
        };
      };

      config = {
        environment.systemPackages = [
          deploy
          peer
        ];

        # The peer can only witness, confirm or start automatic deployments
        # with its key: no shell, no forwarding, no ref, no manual confirmation.
        users.users.alice.openssh.authorizedKeys.keys = [
          ''from="${cfg.peer.address}",restrict,command="/run/current-system/sw/bin/nixos-deploy-peer" ${cfg.peer.key}''
        ];
      };
    };
}
