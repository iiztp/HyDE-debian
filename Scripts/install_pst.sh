#!/usr/bin/env bash
#|---/ /+--------------------------------------+---/ /|#
#|--/ /-| Script to apply post install configs |--/ /-|#
#|-/ /--| Prasanth Rangan                      |-/ /--|#
#|/ /---+--------------------------------------+/ /---|#

scrDir=$(dirname "$(realpath "$0")")
# shellcheck disable=SC1091
if ! source "${scrDir}/global_fn.sh"; then
    echo "Error: unable to source global_fn.sh..."
    exit 1
fi

cloneDir="${cloneDir:-$CLONE_DIR}"
flg_DryRun=${flg_DryRun:-0}

# Sets the default application for a mime type, except in a dry run.
set_default_app() {
    if [ "${flg_DryRun}" -eq 1 ]; then
        print_log -y "[dry-run] " -b " :: " "xdg-mime default $*"
    else
        xdg-mime default "$@"
    fi
}

# sddm
# if pkg_installed sddm; then
#     print_log -c "[DISPLAYMANAGER] " -b "detected :: " "sddm"
#     if [ ! -d /etc/sddm.conf.d ]; then
#         [ ${flg_DryRun} -eq 1 ] || sudo mkdir -p /etc/sddm.conf.d
#     fi
#     if [ ! -f /etc/sddm.conf.d/backup_the_hyde_project.conf ] || [ "${HYDE_INSTALL_SDDM}" = true ]; then
#         print_log -g "[DISPLAYMANAGER] " -b " :: " "configuring sddm..."
#         print_log -g "[DISPLAYMANAGER] " -b " :: " "Select sddm theme:" -r "\n[1]" -b " Candy" -r "\n[2]" -b " Corners"
#         read -p " :: Enter option number : " -r sddmopt

#         case $sddmopt in
#         1) sddmtheme="Candy" ;;
#         *) sddmtheme="Corners" ;;
#         esac

#         if [[ ${flg_DryRun} -ne 1 ]]; then
#             sudo tar -xzf "${cloneDir}/Source/arcs/Sddm_${sddmtheme}.tar.gz" -C /usr/share/sddm/themes/
#             sudo cp /usr/share/sddm/themes/${sddmtheme}/the_hyde_project.conf /etc/sddm.conf.d/
#         fi

#         print_log -g "[DISPLAYMANAGER] " -b " :: " "sddm configured with ${sddmtheme} theme..."
#     else
#         print_log -y "[DISPLAYMANAGER] " -b " :: " "sddm is already configured..."
#     fi

#     if [ ! -f "/usr/share/sddm/faces/${USER}.face.icon" ] && [ -f "${cloneDir}/Source/misc/${USER}.face.icon" ]; then
#         sudo cp "${cloneDir}/Source/misc/${USER}.face.icon" /usr/share/sddm/faces/
#         print_log -g "[DISPLAYMANAGER] " -b " :: " "avatar set for ${USER}..."
#     fi

# else
#     print_log -y "[DISPLAYMANAGER] " -b " :: " "sddm is not installed..."
# fi

# dolphin
if pkg_installed dolphin && pkg_installed xdg-utils; then
    print_log -c "[FILEMANAGER] " -b "detected :: " "dolphin"
    set_default_app org.kde.dolphin.desktop inode/directory
    print_log -g "[FILEMANAGER] " -b " :: " "setting $(xdg-mime query default "inode/directory") as default file explorer..."

else
    print_log -y "[FILEMANAGER]" -b " :: " "dolphin is not installed..."
    print_log -y "[FILEMANAGER]" -b " :: " "Setting $(xdg-mime query default "inode/directory") as default file explorer..."
fi

if pkg_installed firefox && pkg_installed xdg-utils; then
    print_log -c "[BROWSER] " -b "detected :: " "firefox"
    set_default_app firefox.desktop x-scheme-handler/http
    set_default_app firefox.desktop x-scheme-handler/https
    print_log -g "[BROWSER] " -b " :: " "setting $(xdg-mime query default "x-scheme-handler/http") as default browser..."
fi

if pkg_installed codium && pkg_installed xdg-utils; then
    print_log -c "[TEXTEDITOR] " -b "detected :: " "codium"
    set_default_app codium.desktop text/plain
    print_log -g "[TEXTEDITOR] " -b " :: " "setting $(xdg-mime query default "text/plain") as default text editor..."
fi

# fingerprint reader: asks first, and does nothing without a reader
"${scrDir}/setup_fprint.sh" ||
    print_log -y "[FINGERPRINT] " -b " :: " "not set up, run ${scrDir}/setup_fprint.sh to try again"
