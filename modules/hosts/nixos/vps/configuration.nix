# vps's account details.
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
  };
}
