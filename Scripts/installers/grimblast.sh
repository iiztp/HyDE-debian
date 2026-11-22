#!/usr/bin/env bash
# grimblast.sh <name> <git url> <ref>
#
# Not needed by HyDE itself, which calls its own copy at
# ~/.local/lib/hyde/screenshot/grimblast; kept for a system-wide install.

set -e
source "$(dirname "$(realpath "$0")")/_source.sh"

name=$1
link=$2
version=$3

fetch_source "${name}" "${link}" "${version}"

cd grimblast
make all
sudo make install
