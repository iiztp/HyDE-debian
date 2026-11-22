#!/usr/bin/env bash
# git-cmake.sh <name> <git url> <ref> [extra cmake args...]

set -e
source "$(dirname "$(realpath "$0")")/_source.sh"

name=$1
link=$2
version=$3
shift 3 || true

fetch_source "${name}" "${link}" "${version}"

# Without a build type CMake produces an unoptimised build.
cmake -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_BUILD_TYPE=Release "$@" -B build
cmake --build build -j"$(nproc)"
sudo cmake --install build
