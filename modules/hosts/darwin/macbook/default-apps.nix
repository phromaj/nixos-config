# Default applications (Launch Services handlers), applied at login by
# openwith (Homebrew, homebrew.nix) in the GUI session; macOS may ask to
# confirm a change. Launch Services roles of other apps are preserved.
{
  flake.modules.darwin.macbook =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      home = config.users.users.alice.home;
      # app → the file types it opens (UTIs or extensions, default role "all"),
      # and app → the URL schemes it opens.
      types = {
        "com.aone.keka" = {
          role = "viewer";
          uti = [
            "public.zip-archive"
            "com.rarlab.rar-archive"
            "org.7-zip.7-zip-archive"
            "public.tar-archive"
            "org.gnu.gnu-zip-archive"
            "org.gnu.gnu-zip-tar-archive"
            "public.bzip2-archive"
            "public.tar-bzip2-archive"
            "public.xz-archive"
            "public.tar-xz-archive"
            "public.zstandard-archive"
            "public.zstandard-tar-archive"
            "public.lz4-archive"
            "public.lzma-archive"
          ];
        };
        "com.colliderli.iina" = {
          uti = [
            "io.iina.mkv"
            "com.firecore.fileformat.mkv"
            "public.mpeg-4"
            "com.apple.m4v-video"
            "com.apple.quicktime-movie"
            "public.avi"
            "org.webmproject.webm"
            "public.mpeg"
            "public.mpeg-2-video"
            "public.mpeg-2-transport-stream"
            "com.microsoft.windows-media-wmv"
            "public.mp3"
            "com.apple.m4a-audio"
            "public.aac-audio"
            "org.xiph.flac"
            "org.xiph.ogg-audio"
            "io.iina.opus"
            "com.microsoft.waveform-audio"
            "public.aiff-audio"
            "public.m3u-playlist"
          ];
        };
        "net.imput.helium".uti = [
          "com.apple.default-app.web-browser"
          "public.html"
        ];
        "com.coteditor.CotEditor".uti = [
          "public.plain-text"
          "public.rtf"
        ];
        "com.chitaner.Picview".uti = [
          "public.jpeg"
          "public.png"
        ];
        "com.superlogical.rex".uti = [
          "com.apple.terminal.shell-script"
          "public.unix-executable"
        ];
      };
      urls = {
        "net.imput.helium" = [
          "http"
          "https"
        ];
      };
      config' = (pkgs.formats.toml { }).generate "default-apps.toml" {
        schema = 1;
        type = lib.concatLists (
          lib.mapAttrsToList (
            app: t:
            let
              role = t.role or "all";
            in
            map (uti: { inherit app uti role; }) (t.uti or [ ])
            ++ map (extension: { inherit app extension role; }) (t.extension or [ ])
          ) types
        );
        url = lib.concatLists (
          lib.mapAttrsToList (
            app:
            map (scheme: {
              inherit app scheme;
            })
          ) urls
        );
      };
    in
    {
      launchd.user.agents.default-apps = {
        command = "/opt/homebrew/bin/openwith apply ${config'}";
        serviceConfig = {
          RunAtLoad = true;
          StandardOutPath = "${home}/Library/Logs/nix-default-apps.log";
          StandardErrorPath = "${home}/Library/Logs/nix-default-apps.log";
        };
      };
    };
}
