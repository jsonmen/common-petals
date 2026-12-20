{
  description = "Common petals for chryzantema";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    {
      self,
      nixpkgs,
      rust-overlay,
      flake-utils,
    }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        overlays = [ (import rust-overlay) ];
        pkgs = import nixpkgs {
          inherit system overlays;
        };

        rustToolchain = pkgs.rust-bin.stable.latest.default.override {
          extensions = [
            "rust-src"
            "rust-analyzer"
            "clippy"
            "rustfmt"
          ];
          targets = [ "wasm32-unknown-unknown" ];
        };

        petals = pkgs.writeShellApplication {
          name = "petals";
          runtimeInputs = with pkgs; [
            coreutils
            git
            rustToolchain
          ];
          text = builtins.readFile ./petals.sh;
        };
      in
      {
        packages = {
          default = petals;
          petals = petals;
          chryzantema-petals = petals;
        };

        apps = {
          default = {
            type = "app";
            program = "${petals}/bin/petals";
          };
          petals = {
            type = "app";
            program = "${petals}/bin/petals";
          };
          chryzantema-petals = {
            type = "app";
            program = "${petals}/bin/petals";
          };
        };

        devShells.default = pkgs.mkShell {
          nativeBuildInputs = with pkgs; [
            rustToolchain
            pkg-config
            petals
          ];

          RUST_SRC_PATH = "${rustToolchain}/lib/rustlib/src/rust/library";

          shellHook = ''
            export PETALS_REPO_DIR="''${PETALS_REPO_DIR:-$PWD}"
            export PETALS_PLUGIN_DIR="''${PETALS_PLUGIN_DIR:-$HOME/.local/share/chryzantema/wasm_plugins}"
          '';
        };
      }
    );
}
