#!/usr/bin/env bash
# git-make.sh <name> <git url> <ref>

set -e
source "$(dirname "$(realpath "$0")")/_source.sh"

name=$1
link=$2
version=$3

fetch_source "${name}" "${link}" "${version}"

make build
sudo PATH="$PATH:$HOME/.cargo/bin" make install
