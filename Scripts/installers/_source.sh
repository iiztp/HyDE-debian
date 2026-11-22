#!/usr/bin/env bash
# Sourced by the git-* installers. Not an installer itself: install_pkg.sh
# only runs the script named in the second column of pkg_wm.lst.
#
# Builds happen under the user's cache, not the current directory. They used to
# be cloned wherever install_pkg.sh was started from, which is Scripts/, so
# every build tree ended up inside this repository (and got committed).

build_root="${HYDE_BUILD_DIR:-${XDG_CACHE_HOME:-${HOME}/.cache}/hyde/build}"

# fetch_source <name> <git url> <ref>
# Checks out <ref> (tag, branch or commit hash) of <git url> into
# ${build_root}/<name> and cd's into it.
#
# The ref is fetched on every run rather than cloned once with --branch: an
# existing checkout used to be reused as is, so bumping a version in
# pkg_wm.lst silently rebuilt the old one.
fetch_source() {
    local name="$1" link="$2" ref="$3"
    local dir="${build_root}/${name}"

    if [ -z "${name}" ] || [ -z "${link}" ] || [ -z "${ref}" ]; then
        echo "fetch_source: usage: fetch_source <name> <git url> <ref>" >&2
        return 1
    fi

    mkdir -p "${build_root}" || return 1
    if [ ! -d "${dir}/.git" ]; then
        rm -rf "${dir}"
        git init -q "${dir}" || return 1
        git -C "${dir}" remote add origin "${link}" || return 1
    else
        git -C "${dir}" remote set-url origin "${link}" || return 1
    fi

    git -C "${dir}" fetch -q --depth 1 --force origin "${ref}" || {
        echo "fetch_source: cannot fetch '${ref}' from ${link}" >&2
        return 1
    }
    git -C "${dir}" checkout -q --force FETCH_HEAD || return 1
    git -C "${dir}" clean -q -fdx -e build -e target || return 1
    # Only declared submodules: some repositories carry a gitlink with no
    # .gitmodules entry (hyprquery's deps/hyprutils), which git refuses.
    if [ -f "${dir}/.gitmodules" ]; then
        git -C "${dir}" submodule -q update --init --recursive --depth 1 || return 1
    fi
    cd "${dir}" || return 1
}
