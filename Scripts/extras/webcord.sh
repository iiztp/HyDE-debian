#!/usr/bin/env bash

set -e
version=5.0.3
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
wget -qO "${tmp}/webcord.deb" "https://github.com/SpacingBat3/WebCord/releases/download/v${version}/webcord_${version}_amd64.deb"
# apt-get, unlike dpkg -i, also installs the package's dependencies.
sudo apt-get install -y "${tmp}/webcord.deb"

# WebCord does not look for PipeWire cameras by itself, and a MIPI webcam
# (Intel IPU6) is only usable through PipeWire. A launcher in the home folder
# takes precedence over the packaged one and survives its updates.
launcher="${XDG_DATA_HOME:-$HOME/.local/share}/applications/webcord.desktop"
if [ ! -e "${launcher}" ]; then
    mkdir -p "$(dirname "${launcher}")"
    sed 's|^Exec=webcord|& --enable-features=WebRtcPipeWireCamera|' \
        /usr/share/applications/webcord.desktop >"${launcher}"
fi
