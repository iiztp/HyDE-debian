#!/usr/bin/env bash
# Makes alacritty.toml import the colours wallbash writes to wallbash.toml.
# Alacritty reloads its config, imports included, on its own when they change.
#
# Imports load before the importing file, so colours set in alacritty.toml
# itself still win over wallbash; remove them there to follow the theme.

confDir="${confDir:-${XDG_CONFIG_HOME:-$HOME/.config}}"
alacrittyConf="${confDir}/alacritty/alacritty.toml"
import='"~/.config/alacritty/wallbash.toml"'

[ -f "${alacrittyConf}" ] || exit 0
grep -q 'wallbash\.toml' "${alacrittyConf}" && exit 0

if grep -qE '^[[:space:]]*\[general\][[:space:]]*$' "${alacrittyConf}"; then
    if grep -qE '^[[:space:]]*import[[:space:]]*=' "${alacrittyConf}"; then
        # Editing an existing import array in place is too fragile to do blind.
        echo "alacritty: add ${import} to general.import in ${alacrittyConf} to follow wallbash" >&2
        exit 0
    fi
    sed -i "/^[[:space:]]*\[general\][[:space:]]*$/a import = [${import}]" "${alacrittyConf}"
else
    sed -i "1i [general]\nimport = [${import}]\n" "${alacrittyConf}"
fi
