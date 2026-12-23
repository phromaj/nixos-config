# vps's account details, and its place in deployment and CI
# (modules/services/deploy.nix, ci/).
{
  flake.modules.nixos.vps = {
    # Fixed ids: restored data is owned by 1000:1000.
    users.users.alice = {
      uid = 1000;
      extraGroups = [ "web" ];
      # Personal SSH keys: the Mac and homeserver.
      openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHQtR7BLQpG1ZCnvD0Kdb6g098Re3PaAL64q/YhESLxX alice@example.com"
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILsRyYifuaAepAzpUcZAnqs+HwZU5Ia5y4XxiSj+uvVs alice@homeserver"
      ];
      # User units must run without an open session.
      linger = true;
    };
    users.groups.web.gid = 1000;

    deploy = {
      # The web stack's data.
      snapshots = [ "/opt" ];
      peer = {
        address = "100.64.0.1"; # homeserver
        hostKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMBBXjgUw60igHtF5vY6QcI4oo7+wYwc2f6ISPoe2BKN";
        key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILsRyYifuaAepAzpUcZAnqs+HwZU5Ia5y4XxiSj+uvVs homeserver-confirm";
      };
    };

    ci = {
      # Builds aarch64-linux and evaluates the Mac; its Woodpecker steps run
      # on this host (native local agents).
      targets = [
        "vps"
        "macbook"
      ];
      from = [
        "127.0.0.1/32"
        "203.0.113.10/32"
      ];
    };
  };
}
