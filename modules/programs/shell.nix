# The terminal toolset of every machine: command-line tools, small programs
# and portable shortcuts. Shell: fish.nix; prompt: starship.nix; editor: helix.nix.
{
  flake.modules.homeManager.shell =
    {
      pkgs,
      lib,
      config,
      ...
    }:
    let
      # Standalone convenience commands (wrappers, usable from scripts too).
      commands = {
        l = "${lib.getExe pkgs.eza} -l";
        la = "${lib.getExe pkgs.eza} -a";
        ll = "${lib.getExe pkgs.eza} -la";
        lt = "${lib.getExe pkgs.eza} --tree";
      }
      // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
        # Keep sudo's privileged systemctl lookup; do not embed a store sudo.
        ss = "sudo ${lib.getExe' pkgs.systemd "systemctl"} status";
        jf = "${lib.getExe' pkgs.systemd "journalctl"} -f -u";
      };
    in
    {
      # These names have incompatible standard command-line interfaces.
      # Keep the shortcuts in fish without replacing commands used by scripts.
      programs.fish.shellAliases = {
        cat = "${lib.getExe pkgs.bat} -p";
        grep = lib.getExe pkgs.ripgrep;
        ls = lib.getExe pkgs.eza;
        tree = "${lib.getExe pkgs.eza} --tree";
        df = lib.getExe pkgs.duf;
        find = lib.getExe pkgs.fd;
      };

      home.packages =
        lib.mapAttrsToList (
          name: command:
          # Prefer wrappers over same-named binaries installed by other packages.
          lib.hiPrio (
            pkgs.writeShellScriptBin name ''
              exec ${command} "$@"
            ''
          )
        ) commands
        ++ (
          with pkgs;
          [
            # search, text, data
            ripgrep
            fd
            jq
            yq-go
            # files, disk
            dust
            duf
            tree
            _7zz # 7zip
            unar
            rclone
            lftp
            aria2
            broot
            lf
            e2fsprogs
            f3
            # system, network
            fastfetch
            pstree
            wget
            httpie
            iperf3
            speedtest-cli
            unbound # DNS command-line tools; no resolver service is enabled
            # editors, shells
            neovim
            nushell
            # secrets
            sops
            age
            bitwarden-cli
            # remote services
            gh
            cloudflared
            # media, documents
            ffmpeg
            yt-dlp
            pandoc
            leaf-markdown-viewer # Markdown viewer (leaf)
            imagemagick
            leptonica
            libpng.dev # pngfix and png-fix-itxt live in the dev output
            libpst # readpst, lspst and PST converters
            libwebp # cwebp, dwebp and webpmux
            openjpeg # opj_compress and opj_decompress
            vips
            libavif
            exiftool
            ghostscript
            tesseract
          ]
          # NixOS provides mosh and mtools through its system modules.
          ++ lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
            mosh
            mtools
          ]
        );

      programs.tmux.enable = true;

      home.sessionVariables = {
        PAGER = "less -FRX";
        # The admin key editing the secrets.yaml files (sops defaults to ~/Library on macOS).
        SOPS_AGE_KEY_FILE = "${config.xdg.configHome}/sops/age/keys.txt";
      };

      programs.zoxide = {
        enable = true;
        options = [
          "--cmd"
          "cd"
        ];
      };
      programs.fzf.enable = true;
      programs.eza = {
        enable = true;
        enableFishIntegration = false; # portable wrappers are declared above
      };
      programs.btop.enable = true;
      programs.yazi.enable = true;
      # yz: yazi from the current repository's root (else the current directory);
      # quitting with q cds the shell into the last visited directory, Q does not.
      # Alt-y runs it from the prompt.
      programs.fish = {
        functions.yz = ''
          set -l root (command git rev-parse --show-toplevel 2>/dev/null; or echo $PWD)
          ${config.programs.yazi.shellWrapperName} $root $argv
        '';
        interactiveShellInit = ''
          bind alt-y 'yz; commandline -f repaint'
        '';
      };
      programs.tealdeer = {
        enable = true;
        # tealdeer updates itself when its cache is stale: no need for an extra
        # service (one less "sh" login item on the Mac)
        enableAutoUpdates = false;
        settings.updates.auto_update = true;
      };
    };
}
