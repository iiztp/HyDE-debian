#!/usr/bin/env bash
# shellcheck disable=SC2154
# shellcheck disable=SC1091
#|---/ /+----------------------------------------+---/ /|#
#|--/ /-| Script to install pkgs from input list |--/ /-|#
#|-/ /--| Prasanth Rangan                        |-/ /--|#
#|/ /---+----------------------------------------+/ /---|#
#
# usage: install_pkg.sh [list]
#   Installs pkg_deps.lst, pkg_core.lst, then [list] (install.sh passes the
#   user's custom list plus any nvidia packages), then pkg_wm.lst and
#   pkg_extra.lst.

scrDir=$(dirname "$(realpath "$0")")
if ! source "${scrDir}/global_fn.sh"; then
    echo "Error: unable to source global_fn.sh..."
    exit 1
fi
# global_fn.sh turns errexit on; a single failed package must not end the run.
set +e

flg_DryRun=${flg_DryRun:-0}
export log_section="package"
listUser="${1:-}"

# Prints the package names of a list: comments, blank lines and spaces removed.
list_names() {
    cut -d '#' -f 1 "$1" | tr -d '[:blank:]' | sed '/^$/d'
}

#-----------------------------#
# remove blacklisted packages #
#-----------------------------#
if [ -f "${scrDir}/pkg_black.lst" ]; then
    mapfile -t pkgBlack < <(list_names "${scrDir}/pkg_black.lst")
else
    pkgBlack=()
fi

is_blacklisted() {
    local pkg
    for pkg in "${pkgBlack[@]}"; do
        [ "${pkg}" = "$1" ] && return 0
    done
    return 1
}

install_from_list() {
    local listPkg="$1" pkg
    local missing=()

    [ -f "${listPkg}" ] || return 0
    while read -r pkg; do
        if is_blacklisted "${pkg}"; then
            echo -e "\033[0;33m[skip]\033[0m ${pkg} is blacklisted..."
        elif pkg_installed "${pkg}"; then
            echo -e "\033[0;33m[skip]\033[0m ${pkg} is already installed..."
        elif pkg_available "${pkg}"; then
            missing+=("${pkg}")
        else
            echo -e "\033[0;31m[error]\033[0m unknown package ${pkg}, not in any enabled apt source..."
        fi
    done < <(list_names "${listPkg}")

    [ "${#missing[@]}" -eq 0 ] && return 0
    echo -e "\033[0;32m[o]\033[0m Installing from the debian repos :: ${missing[*]}"
    [ "${flg_DryRun}" -eq 1 ] && return 0

    # One transaction is much faster; if apt refuses it as a whole (a single
    # broken package does that), retry one by one so the rest still lands.
    if ! sudo apt-get install -y "${missing[@]}"; then
        for pkg in "${missing[@]}"; do
            sudo apt-get install -y "${pkg}" ||
                echo -e "\033[0;31m[error]\033[0m failed to install ${pkg}..."
        done
    fi
}

# Install dependencies and softwares
if [ -z "${use_default:-}" ]; then
    echo -e "\033[0;31mNote: Installing with APT in CLI is at risks, be sure you know what you do before continuing.\033[0m You can install the packages manually and go back to this script if needed."
    read -r -p " :: Press y to continue : " aptwarning
    case ${aptwarning} in
    y | Y) ;;
    *) exit 0 ;;
    esac
fi

[ "${flg_DryRun}" -eq 1 ] || sudo apt-get update

echo ""
echo -e "\033[0;35m[o]\033[0m Installing dependencies..."
echo ""
install_from_list "${scrDir}/pkg_deps.lst"

echo ""
echo -e "\033[0;35m[o]\033[0m Installing core packages..."
echo ""
install_from_list "${scrDir}/pkg_core.lst"

if [ -n "${listUser}" ] && [ -f "${listUser}" ]; then
    echo ""
    echo -e "\033[0;35m[o]\033[0m Installing user and driver packages..."
    echo ""
    install_from_list "${listUser}"
fi

# Installing Rust
# rustup is installed by its own script, not by dpkg, so look for the binary.
if ! command -v rustup &>/dev/null && [ ! -x "${HOME}/.cargo/bin/rustup" ]; then
    echo ""
    echo -e "\033[0;35m[o]\033[0m Installing Rust..."
    echo ""
    if [ "${flg_DryRun}" -ne 1 ]; then
        curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
    fi
else
    echo -e "\033[0;33m[skip]\033[0m Rust is already installed..."
fi
[ -f "${HOME}/.cargo/env" ] && source "${HOME}/.cargo/env"

# Install WM packages (from apt or built from source)
echo ""
echo -e "\033[0;35m[o]\033[0m Installing WM packages..."
echo ""
# The list is read on fd 3, not stdin: the installers inherit stdin, and once
# apt really installs something, dpkg hooks (needrestart, apt-listchanges,
# debconf) read it and swallowed the rest of the list, so the loop ended
# after the first package that was not installed yet.
while IFS='|' read -r name script version argument extra <&3; do
    name="${name//[[:blank:]]/}"
    script="${script//[[:blank:]]/}"
    version="${version//[[:blank:]]/}"
    argument="${argument//[[:blank:]]/}"
    [ -z "${name}" ] && continue
    if is_blacklisted "${name}"; then
        echo -e "\033[0;33m[skip]\033[0m ${name} is blacklisted..."
        continue
    fi
    if [ ! -f "${scrDir}/installers/${script}.sh" ]; then
        echo -e "\033[0;31m[error]\033[0m ${name}: unknown installer '${script}'..."
        continue
    fi

    echo -e "\033[0;32m[o]\033[0m Installing ${name} with ${script}..."
    [ "${flg_DryRun}" -eq 1 ] && continue
    # The fifth column holds extra build options, split on purpose.
    # shellcheck disable=SC2086
    if ! (cd "${scrDir}" && bash "./installers/${script}.sh" "${name}" "${argument}" "${version}" ${extra}); then
        echo -e "\033[0;31m[error]\033[0m ${name} failed to install with ${script}..."
    fi
done 3< <(cut -d '#' -f 1 "${scrDir}/pkg_wm.lst")

# Install extra
echo ""
echo -e "\033[0;35m[o]\033[0m Installing extra packages..."
echo ""
# fd 3 for the same reason as the WM loop above.
while read -r input <&3; do
    if is_blacklisted "${input}"; then
        echo -e "\033[0;33m[skip]\033[0m ${input} is blacklisted..."
        continue
    fi
    if [ ! -f "${scrDir}/extras/${input}.sh" ]; then
        echo -e "\033[0;31m[error]\033[0m ${input}: no script at extras/${input}.sh..."
        continue
    fi
    echo -e "\033[0;32m[o]\033[0m Installing ${input} from script..."
    [ "${flg_DryRun}" -eq 1 ] && continue
    bash "${scrDir}/extras/${input}.sh" ||
        echo -e "\033[0;31m[error]\033[0m ${input} failed to install..."
done 3< <(list_names "${scrDir}/pkg_extra.lst")
