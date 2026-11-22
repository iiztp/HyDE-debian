#!/usr/bin/env bash
# apt.sh <package> [apt-get options...]
#
# pkg_wm.lst columns are name|apt|<unused>|<options>, so the options arrive
# as the second argument; they are split on purpose (e.g. two flags).

name=$1
opt=$2

# shellcheck disable=SC2086
sudo apt-get install -y ${opt} "${name}" || exit 1

# A binary left over from an earlier source build in /usr/local/bin comes
# first in PATH and silently keeps running instead of the packaged one.
dpkg -L "${name}" 2>/dev/null | grep -E '^/usr/bin/[^/]+$' | while read -r bin; do
    first="$(type -P "${bin##*/}" 2>/dev/null)"
    if [ -n "${first}" ] && [ "${first}" != "${bin}" ] && [ "$(realpath "${first}")" != "$(realpath "${bin}")" ]; then
        echo -e "\033[0;33m[warn]\033[0m ${first} shadows ${bin} from the ${name} package; remove the stale copy" >&2
    fi
done
exit 0
