#!/usr/bin/env bash
# git-make.sh <name> <git url> <ref> [build target]
#
# The build runs as the user; `make install` then only copies. Satty's plain
# `build` target is a debug build, and its install target depends on the
# release binary, so `make install` used to compile a second time, as root.

set -e
source "$(dirname "$(realpath "$0")")/_source.sh"

name=$1
link=$2
version=$3
target=${4:-build}

fetch_source "${name}" "${link}" "${version}"

make "${target}"
sudo PATH="$PATH:$HOME/.cargo/bin" make install
