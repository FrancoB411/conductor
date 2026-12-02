{
  # make start builds and runs Conductor in this devShell, so each machine gets the same tools (dendral/conductor#39).
  # flake.lock pins nixpkgs at the revision of dendral-platform's flake.lock, so both share one Elixir in /nix/store.
  # Claude Code is not here: setup-session-user.sh in dendral-platform installs the version of controls.txt.
  description = "Conductor's tools: Elixir, Erlang, Elan, tmux and git, locked for every machine that runs Conductor";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      beam = pkgs.beam27Packages;
    in {
      # mkShell brings the C compiler and make that exqlite needs to build.
      # Elan fetches the Lean of the lean-toolchain file, which Lynx needs to check the laws of test/laws/ (conductor#64).
      devShells.${system}.default = pkgs.mkShell {
        packages = [ beam.erlang beam.elixir_1_20 pkgs.elan pkgs.tmux pkgs.git ];
      };
    };
}
