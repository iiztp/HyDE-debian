#!/usr/bin/env bash
# Provides the "us" layout's "qwerty-fr" variant used in ~/.config/hypr/hyprland.lua

set -e
version=0.7.3
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
wget -qO "${tmp}/qwerty-fr.deb" "https://github.com/qwerty-fr/qwerty-fr/releases/download/v${version}/qwerty-fr_${version}_linux.deb"
# apt-get, unlike dpkg -i, also installs the package's dependencies.
sudo apt-get install -y "${tmp}/qwerty-fr.deb"
