#!/usr/bin/env bash
# shellcheck disable=SC2154
#|---/ /+------------------------------------+---/ /|#
#|--/ /-| Script to extract fonts and themes |--/ /-|#
#|-/ /--| Prasanth Rangan                    |-/ /--|#
#|/ /---+------------------------------------+/ /---|#
#
# See restore_fnt.lst for the two line formats (local archive, or download).

flg_DryRun=${flg_DryRun:-0}

scrDir=$(dirname "$(realpath "$0")")
export log_section="extract"
# shellcheck disable=SC1091
if ! source "${scrDir}/global_fn.sh"; then
    echo -e "\e[31mError: unable to source global_fn.sh..."
    exit 1
fi
# global_fn.sh turns errexit on: one missing or broken archive used to end
# this script, and install.sh with it. Failures are reported at the end.
set +e

arcCache="${cacheDir}/arcs"
failed=()

# Runs "$@", as root when the target directory is not writable by the user.
as_owner() {
    local tgt="$1"
    shift
    if [ -w "${tgt}" ]; then
        "$@"
    else
        sudo "$@"
    fi
}

# fetch_archive <url> <sha256>: prints the path of a verified copy in the cache.
fetch_archive() {
    local url="$1" sum="$2"
    local file="${arcCache}/${url##*/}"

    mkdir -p "${arcCache}" || return 1
    if [ -f "${file}" ] && echo "${sum}  ${file}" | sha256sum -c --status; then
        echo "${file}"
        return 0
    fi
    if ! curl -fsSL --retry 3 -o "${file}.part" "${url}"; then
        rm -f "${file}.part"
        return 1
    fi
    if ! echo "${sum}  ${file}.part" | sha256sum -c --status; then
        print_log -err "checksum" "mismatch for ${url}, not installing it" >&2
        rm -f "${file}.part"
        return 1
    fi
    mv -f "${file}.part" "${file}" && echo "${file}"
}

# install_download <name> <target> <url> <sha256>
install_download() {
    local name="$1" tgt="$2" url="$3" sum="$4"
    local file tmp src entries

    file="$(fetch_archive "${url}" "${sum}")" || return 1
    tmp="$(mktemp -d)" || return 1
    case "${file}" in
    *.zip) unzip -q -o "${file}" -d "${tmp}" ;;
    *) tar -xf "${file}" -C "${tmp}" ;;
    esac || {
        rm -rf "${tmp}"
        return 1
    }

    # Copy the contents, without a single top-level folder if there is one.
    src="${tmp}"
    mapfile -t entries < <(find "${tmp}" -mindepth 1 -maxdepth 1)
    if [ "${#entries[@]}" -eq 1 ] && [ -d "${entries[0]}" ]; then
        src="${entries[0]}"
    fi

    mkdir -p "${tgt}" 2>/dev/null || sudo mkdir -p "${tgt}"
    as_owner "${tgt}" cp -rf "${src}/." "${tgt}/"
    local rc=$?
    rm -rf "${tmp}"
    return "${rc}"
}

while IFS='|' read -r fnt tgt url sum; do
    fnt="${fnt//[[:space:]]/}"
    # Skip comments and blank lines
    [[ -z "${fnt}" || "${fnt}" == \#* ]] && continue
    [ -z "${tgt}" ] && continue
    tgt=$(eval "echo ${tgt}")

    if [[ "${tgt}" =~ /(usr|usr\/local)\/share/ && -d /run/current-system/sw/share/ ]]; then
        echo "Detected NixOS system, changing target to /run/current-system/sw/share/..."
        continue
    fi

    if [ "${flg_DryRun}" -eq 1 ]; then
        print_log -y "[dry-run] " "${fnt}" -r " --> " "${tgt}... "
        continue
    fi

    if [ -n "${url}" ]; then
        if install_download "${fnt}" "${tgt}" "${url}" "${sum}"; then
            print_log "${url##*/}" -r " --> " "${tgt}... "
        else
            print_log -err "download" "${fnt} from ${url} FAILED"
            failed+=("${fnt}")
        fi
        continue
    fi

    arc="${cloneDir}/Source/arcs/${fnt}.tar.gz"
    if [ ! -f "${arc}" ]; then
        print_log -err "missing" "${arc}"
        failed+=("${fnt}")
        continue
    fi

    if [ ! -d "${tgt}" ] && ! mkdir -p "${tgt}"; then
        print_log -warn "create" "directory as root instead..."
        sudo mkdir -p "${tgt}"
    fi
    [ -w "${tgt}" ] || print_log -warn "not writable" "Extracting as root: ${tgt} "
    if as_owner "${tgt}" tar -xzf "${arc}" -C "${tgt}/"; then
        print_log "${fnt}.tar.gz" -r " --> " "${tgt}... "
    else
        print_log -err "extraction FAILED" "${arc} --> ${tgt}"
        failed+=("${fnt}")
    fi

done <"${scrDir}/restore_fnt.lst"
echo ""
print_log -stat "rebuild" "font cache"
[ "${flg_DryRun}" -eq 1 ] || fc-cache -f

if [ "${#failed[@]}" -gt 0 ]; then
    print_log -warn "fonts" "not installed: ${failed[*]} (re-run Scripts/restore_fnt.sh once fixed)"
fi
exit 0
