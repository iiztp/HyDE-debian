#!/usr/bin/env bash

set -e
version=4.11.1
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
wget -qO "${tmp}/webcord.deb" "https://github.com/SpacingBat3/WebCord/releases/download/v${version}/webcord_${version}_amd64.deb"
# apt-get, unlike dpkg -i, also installs the package's dependencies.
sudo apt-get install -y "${tmp}/webcord.deb"
