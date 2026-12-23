# Editor, the default one everywhere.
{
  flake.modules.homeManager.helix = {
    programs.helix = {
      enable = true;
      defaultEditor = true;
      settings = {
        theme = "base16_transparent";
        editor = {
          true-color = true;
          mouse = false;
          cursor-shape = {
            insert = "bar";
            normal = "block";
            select = "underline";
          };
          file-picker = {
            hidden = false;
          };
        };
      };
    };
  };
}
