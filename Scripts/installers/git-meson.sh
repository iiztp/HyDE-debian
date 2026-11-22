#!/usr/bin/env bash
# git-meson.sh <name> <git url> <ref> [extra meson args...]

set -e
source "$(dirname "$(realpath "$0")")/_source.sh"

name=$1
link=$2
version=$3
shift 3 || true

fetch_source "${name}" "${link}" "${version}"

# `meson build` refused to run again on an existing build directory, and
# defaulted to /usr/local unlike every other installer here.
if [ -d build ]; then
    meson setup --reconfigure build --prefix=/usr --buildtype=release "$@"
else
    meson setup build --prefix=/usr --buildtype=release "$@"
fi
ninja -C build
sudo ninja -C build install
