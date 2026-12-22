{
  # make start builds and runs Conductor in this devShell, so each machine gets the same tools (dendral/conductor#39).
  # flake.lock pins nixpkgs at the revision of dendral-platform's flake.lock, so both share one Elixir in /nix/store.
  # Claude Code is not here: setup-session-user.sh in dendral-platform installs the version of controls.txt.
  description = "Conductor's tools: Elixir, Erlang, Elan, tmux, git, and the browser and fonts of the visual test, locked for every machine that runs Conductor";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      beam = pkgs.beam27Packages;
      # The visual test (test/visual/) draws its pictures with this Chromium and these fonts only, on the workstation and
      # in CI, so a baseline made on one matches the other pixel for pixel (conductor#406). The pages draw their text in
      # the Inter that the app bundles; these fonts are only the fallbacks of the browser. fonts.conf lists only them, so
      # no font of the host takes part.
      playwright = pkgs.playwright-driver;
      fonts = [ pkgs.dejavu_fonts pkgs.liberation_ttf pkgs.noto-fonts-color-emoji ];
      # makeFontsConf also reads /etc/fonts, /usr/share/fonts and the user's fonts, so this fonts.conf is written here: the
      # folders of the fonts above, and the rules of the pinned fontconfig, but not 50-user.conf and 51-local.conf, which
      # read the rules of the user and of the host.
      fontsConf = pkgs.runCommand "fonts.conf" { } ''
        {
          echo '<?xml version="1.0"?>'
          echo '<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">'
          echo '<fontconfig>'
          for dir in ${toString fonts}; do echo "  <dir>$dir</dir>"; done
          for rule in ${pkgs.fontconfig.out}/etc/fonts/conf.d/*.conf; do
            case "$(basename "$rule")" in
              50-user.conf | 51-local.conf) ;;
              *) echo "  <include>$rule</include>" ;;
            esac
          done
          echo '  <cachedir prefix="xdg">fontconfig</cachedir>'
          echo '</fontconfig>'
        } > $out
      '';
    in {
      # The tools that the root step builds from the root-owned copy of this flake, keeps with an out-link each, and pins
      # by their /nix/store path (scripts/setup-session-helper.sh).
      packages.${system} = {
        # The Podman of the Engineers' containers (conductor#653).
        podman = pkgs.podman;
        # The tmux of the devShell, so `conductor attach` talks to Conductor's tmux server with its version (conductor#676).
        tmux = pkgs.tmux;
        # The store of the machine metrics, and the program that reads those of this machine: the units conductor-metrics
        # and conductor-node-exporter (conductor#668).
        victoriametrics = pkgs.victoriametrics;
        node-exporter = pkgs.prometheus-node-exporter;
      };

      # mkShell brings the C compiler and make that exqlite needs to build.
      # Elan fetches the Lean of the lean-toolchain file, which Lynx needs to check the laws of test/laws/ (conductor#64).
      # Node runs Playwright, whose npm version test/visual/package.json pins at playwright.version: the npm package and
      # the browser of nixpkgs must be the same release (test/architecture/pinned_browser_test.exs).
      devShells.${system}.default = pkgs.mkShell {
        # diff-cover runs the changed-line gate of `mix precommit`, as CI runs it (conductor#415).
        # inotify-tools gives inotifywait, through which Conductor watches its Claude login file (conductor#564).
        packages = [ beam.erlang beam.elixir_1_20 pkgs.elan pkgs.tmux pkgs.git pkgs.nodejs pkgs.python3Packages.diff-cover pkgs.inotify-tools ] ++ fonts;
        # Chromium and the headless shell that Playwright runs by default; no Firefox, WebKit or ffmpeg to download.
        PLAYWRIGHT_BROWSERS_PATH = "${playwright.browsers.override { withFirefox = false; withWebkit = false; withFfmpeg = false; }}";
        PLAYWRIGHT_SKIP_VALIDATE_HOST_REQUIREMENTS = "true";
        FONTCONFIG_FILE = fontsConf;
        passthru.playwrightVersion = playwright.version;
      };
    };
}
