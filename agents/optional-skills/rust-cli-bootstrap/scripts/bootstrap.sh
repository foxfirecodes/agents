#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'HELP'
Usage: bootstrap.sh NEW_DIRECTORY [CLI_NAME]
Create a Cargo CLI workspace for x86-64 and ARM64 Linux (GNU) and macOS.
CLI_NAME defaults to the directory name. The parent directory must exist.
Optional exact pins: RUST_VERSION, ZIG_VERSION, CARGO_ZIGBUILD_VERSION.
HELP
}
die() { printf 'bootstrap: %s\n' "$*" >&2; exit 1; }
if [[ ${1:-} == --help || ${1:-} == -h ]]; then usage; exit 0; fi
if (( $# < 1 || $# > 2 )) || [[ -z $1 ]]; then usage >&2; exit 2; fi

# Resolve the destination before changing into the private staging workspace.
dest=$1
[[ $dest == /* ]] || dest=$PWD/$dest
while [[ $dest != / && $dest == */ ]]; do dest=${dest%/}; done
[[ ! -e $dest && ! -L $dest ]] || die "destination already exists: $dest"
[[ -d $(dirname "$dest") ]] || die "parent directory must exist: $(dirname "$dest")"
name=${2-${dest##*/}}
[[ $name =~ ^[a-z][a-z0-9_-]*$ && $name != xtask ]] ||
    die "use a lowercase Cargo binary name starting with a letter, other than xtask"
command -v mise >/dev/null || die 'install mise first (https://mise.jdx.dev/)'

stage=$(mktemp -d "${TMPDIR:-/tmp}/rust-cli-bootstrap.XXXXXXXX")
stage=$(cd "$stage" && pwd -P)
trap 'rm -rf -- "$stage"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
cd "$stage"

pin() {
    local version=$2
    if [[ -z $version ]]; then version=$(mise latest "$1") || return 1; fi
    [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
        die "expected an exact stable version for $1, got '$version'"
    printf '%s\n' "$version"
}
rust=$(pin rust "${RUST_VERSION:-}")
zig=$(pin zig "${ZIG_VERSION:-}")
zigbuild=$(pin cargo:cargo-zigbuild "${CARGO_ZIGBUILD_VERSION:-}")

# A workspace boundary keeps cargo new from editing an enclosing workspace.
printf '[workspace]\nresolver = "3"\nmembers = []\n' > Cargo.toml
mise install "rust@$rust"
cargo=(mise exec "rust@$rust" -- cargo)
"${cargo[@]}" new --vcs none --bin --name "$name" cli
"${cargo[@]}" new --vcs none --bin xtask
printf 'default-members = ["cli"]\n' >> Cargo.toml
# Keep the build tool out of the package registry.
sed '/^\[package\]$/a\
publish = false
' xtask/Cargo.toml > xtask/Cargo.toml.new
mv xtask/Cargo.toml.new xtask/Cargo.toml

mkdir .cargo
cat > .cargo/config.toml <<'TOML'
[alias]
xtask = "run --locked --quiet --package xtask --"
TOML
printf '/target/\n' > .gitignore

# Generate the rustup, zigbuild and DevPlay inputs from the same triples.
targets=(
    x86_64-unknown-linux-gnu
    aarch64-unknown-linux-gnu
    x86_64-apple-darwin
    aarch64-apple-darwin
)
cat > xtask/src/main.rs <<'RS'
use std::{env, error::Error, path::Path, process::Command};

fn main() -> Result<(), Box<dyn Error>> {
    let args: Vec<_> = env::args_os().skip(1).collect();
    if args.len() != 1 || args[0] != "dist" {
        return Err("usage: cargo xtask dist".into());
    }

    let root = Path::new(env!("CARGO_MANIFEST_DIR")).parent().unwrap();
    let cargo = env::var_os("CARGO").unwrap_or_else(|| "cargo".into());
    let mut build = Command::new(cargo);
    build.current_dir(root).args([
        "zigbuild",
        "--locked",
        "--release",
        "--target-dir",
        "target",
        "--bin",
RS
printf '        "%s",\n' "$name" >> xtask/src/main.rs
for target in "${targets[@]}"; do
    arch=${target%%-*}
    case $target in
        *-linux-gnu)    platform=linux-$arch; zig_target=$target.2.17 ;;
        *-apple-darwin) platform=macos-$arch; zig_target=$target ;;
    esac
    printf '        "--target",\n        "%s",\n' "$zig_target" >> xtask/src/main.rs
    artifact=target/$target/release/$name
    printf '[targets.%s]\nfiles = ["%s"]\ncommand = ["%s"]\n\n' \
        "$platform" "$artifact" "$artifact" >> devplay.toml
done
cat >> xtask/src/main.rs <<'RS'
    ]);
    if env::var_os("MACOSX_DEPLOYMENT_TARGET").is_none() {
        build.env("MACOSX_DEPLOYMENT_TARGET", "11.0");
    }
    let status = build.status()?;
    if !status.success() {
        return Err(format!("cargo zigbuild failed with {status}").into());
    }
    Ok(())
}
RS
"${cargo[@]}" generate-lockfile --offline

cat > mise.toml <<TOML
[tools]
rust = "$rust"
zig = "$zig"
"cargo:cargo-zigbuild" = "$zigbuild"

[tasks.setup]
description = "Install the four Rust target standard libraries"
raw = true
run = "rustup target add ${targets[*]}"

[tasks.dist]
description = "Build all four release binaries for DevPlay"
depends = ["setup"]
raw = true
run = "cargo xtask dist"
TOML

# mkdir also rejects a destination created by another process during scaffolding.
mkdir "$dest"
shopt -s dotglob
mv -- "$stage"/* "$dest/"
printf 'Created %s\n' "$dest"
printf '  cd %q\n  mise trust mise.toml\n  mise install\n  mise run dist\n' "$dest"
