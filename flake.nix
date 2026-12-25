{
  description = "Common petals for chryzantema";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    flake-utils.url = "github:numtide/flake-utils";
    crane.url = "github:ipetkov/crane";
  };

  outputs =
    {
      self,
      nixpkgs,
      rust-overlay,
      flake-utils,
      crane,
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

        craneLib = (crane.mkLib pkgs).overrideToolchain rustToolchain;

        petals = pkgs.writeShellApplication {
          name = "petals";
          runtimeInputs = with pkgs; [
            coreutils
            git
            rustToolchain
          ];
          text = builtins.readFile ./petals.sh;
        };

        # Find all immediate subdirectories containing a Cargo.toml
        entries = builtins.readDir ./.;
        rustPkgs = builtins.filter (
          name: entries.${name} == "directory" && builtins.pathExists (./. + "/${name}/Cargo.toml")
        ) (builtins.attrNames entries);

        mkCrateCheck =
          name:
          let
            src = craneLib.cleanCargoSource (./. + "/${name}");
            commonArgs = {
              inherit src;
              pname = name;
              strictDeps = true;
              nativeBuildInputs = with pkgs; [ pkg-config ];
            };
            cargoArtifacts = craneLib.buildDepsOnly commonArgs;
          in
          craneLib.cargoClippy (
            commonArgs
            // {
              inherit cargoArtifacts;
              cargoClippyExtraArgs = "--all-targets -- -D warnings";
            }
          );

        mkCrateFmtCheck =
          name:
          craneLib.cargoFmt {
            src = craneLib.cleanCargoSource (./. + "/${name}");
            pname = "${name}-fmt";
          };

        mkCrateTestCheck =
          name:
          let
            src = craneLib.cleanCargoSource (./. + "/${name}");
            commonArgs = {
              inherit src;
              pname = "${name}-test";
              strictDeps = true;
              nativeBuildInputs = with pkgs; [ pkg-config ];
            };
            cargoArtifacts = craneLib.buildDepsOnly commonArgs;
          in
          craneLib.cargoTest (
            commonArgs
            // {
              inherit cargoArtifacts;
            }
          );

        crateChecks = builtins.listToAttrs (
          builtins.concatMap (name: [
            {
              name = "rust-${name}-clippy";
              value = mkCrateCheck name;
            }
            {
              name = "rust-${name}-fmt";
              value = mkCrateFmtCheck name;
            }
            {
              name = "rust-${name}-test";
              value = mkCrateTestCheck name;
            }
          ]) rustPkgs
        );
      in
      {
        packages = {
          default = petals;
          inherit petals;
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

        checks = crateChecks // {
          petals-shellcheck =
            pkgs.runCommand "petals-shellcheck"
              {
                nativeBuildInputs = [ pkgs.shellcheck ];
              }
              ''
                shellcheck ${./petals.sh}
                touch $out
              '';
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
