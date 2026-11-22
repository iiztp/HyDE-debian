#!/usr/bin/env bash
# git-rust.sh <name> <git url> <ref>

set -e
source "$(dirname "$(realpath "$0")")/_source.sh"
[ -f "${HOME}/.cargo/env" ] && source "${HOME}/.cargo/env"

name=$1
link=$2
version=$3

fetch_source "${name}" "${link}" "${version}"

locked=()
[ -f Cargo.lock ] && locked=(--locked)
cargo build --release "${locked[@]}"

# Only the executables: copying target/release/* also put cargo's build/,
# deps/ and incremental/ directories and the *.d files into /usr/bin.
find target/release -maxdepth 1 -type f -executable -print0 |
    xargs -0 -r sudo install -m755 -t /usr/bin
