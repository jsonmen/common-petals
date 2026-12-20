#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="${PETALS_REPO_DIR:-$(pwd)}"
PLUGIN_DIR="${PETALS_PLUGIN_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/chryzantema/wasm_plugins}"
TARGET="wasm32-unknown-unknown"
PROFILE="release"
AUTO_YES=0

usage() {
  cat <<'EOF'
Usage:
  petals update
  petals install [-y] [plugin_name]

Commands:
  update                 Pull latest changes from git (ff-only).
  install [-y] [plugin]  Build plugin(s) to wasm32-unknown-unknown and copy
                         artifacts into PLUGIN_DIR. Omit plugin to install all.

Environment:
  PETALS_REPO_DIR        Bundle root directory (default: current working directory)
  PETALS_PLUGIN_DIR      Destination directory for .wasm files
EOF
}

die() {
  echo "error: $*" >&2
  exit 1
}

find_plugins() {
  local found=0
  for dir in "$REPO_DIR"/*/; do
    [ -d "$dir" ] || continue
    if [ -f "${dir}Cargo.toml" ]; then
      basename "$dir"
      found=1
    fi
  done
  if [ "$found" -eq 0 ]; then
    die "No Rust plugin directories (with Cargo.toml) found in $REPO_DIR"
  fi
}

install_one() {
  local name="$1"
  local plugin_dir="$REPO_DIR/$name"
  local manifest="$plugin_dir/Cargo.toml"

  [ -f "$manifest" ] || die "Plugin '$name' not found or missing Cargo.toml at $manifest"

  echo "==> Building $name ($TARGET, $PROFILE)..."
  cargo build --manifest-path "$manifest" --target "$TARGET" --release

  local target_dir="$plugin_dir/target/$TARGET/$PROFILE"
  local artifacts=()
  shopt -s nullglob
  artifacts=("$target_dir"/*.wasm)
  shopt -u nullglob

  if [ "${#artifacts[@]}" -eq 0 ]; then
    die "No .wasm artifact produced for '$name' in $target_dir"
  fi

  mkdir -p "$PLUGIN_DIR"

  for src in "${artifacts[@]}"; do
    local base dst reply
    base="$(basename "$src")"
    dst="$PLUGIN_DIR/$base"

    if [ -e "$dst" ] && [ "$AUTO_YES" -eq 0 ]; then
      if [ ! -t 0 ]; then
        die "$dst already exists; re-run with -y to overwrite"
      fi
      printf "Replace existing %s? [y/N] " "$dst"
      read -r reply
      case "$reply" in
        [yY]|[yY][eE][sS]) ;;
        *)
          echo "Skipping $base"
          continue
          ;;
      esac
    fi

    cp -f "$src" "$dst"
    echo "Installed $base -> $dst"
  done
}

cmd="${1:-}"
[ -n "$cmd" ] || { usage; exit 1; }
shift

case "$cmd" in
  update)
    git -C "$REPO_DIR" pull --ff-only
    ;;
  install)
    plugin=""
    while [ "$#" -gt 0 ]; do
      case "$1" in
        -y|--yes)
          AUTO_YES=1
          ;;
        -h|--help)
          usage
          exit 0
          ;;
        -*)
          die "Unknown flag: $1"
          ;;
        *)
          [ -z "$plugin" ] || die "Unexpected argument: $1"
          plugin="$1"
          ;;
      esac
      shift
    done

    if [ -n "$plugin" ]; then
      install_one "$plugin"
    else
      while IFS= read -r name; do
        install_one "$name"
      done < <(find_plugins)
    fi
    ;;
  -h|--help|help)
    usage
    ;;
  *)
    usage
    exit 1
    ;;
esac
