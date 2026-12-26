#!/usr/bin/env bash
#|---/ /+-------------------------------------+---/ /|#
#|--/ /-| Script to apply pre install configs |--/ /-|#
#|-/ /--| Prasanth Rangan                     |-/ /--|#
#|/ /---+-------------------------------------+/ /---|#

scrDir=$(dirname "$(realpath "$0")")
# shellcheck disable=SC1091
if ! source "${scrDir}/global_fn.sh"; then
    echo "Error: unable to source global_fn.sh..."
    exit 1
fi

flg_DryRun=${flg_DryRun:-0}
flg_Grub=${flg_Grub:-1}
flg_Nvidia=${flg_Nvidia:-1}
flg_Grub=${flg_Grub:-1}
flg_Nvidia=${flg_Nvidia:-1}

# Python environment setup. The installer runs the same function on its own for
# a restore, which needs the environment without the bootloader and pacman
# changes that follow here.
setup_python_env || exit 1

# Sets KEY=VALUE in the grub defaults, appending it when absent.
set_grub_key() {
    local grubfile="/etc/default/grub"
    if grep -q "^${1}=" "${grubfile}"; then
        sudo sed -i "s|^${1}=.*|${1}=${2}|" "${grubfile}"
    else
        echo "${1}=${2}" | sudo tee -a "${grubfile}" >/dev/null
    fi
}

# Installs the grub theme "$1" under /boot. GRUB runs before the root is
# unlocked: with an encrypted disk it cannot read /usr/share, and grub-mkconfig
# then leaves the theme out without a word.
install_grub_theme() {
    # shellcheck disable=SC2154
    sudo mkdir -p /boot/grub/themes &&
        sudo tar -xzf "${cloneDir}/Source/arcs/Grub_${1}.tar.gz" --no-same-owner -C /boot/grub/themes/ &&
        set_grub_key GRUB_THEME "\"/boot/grub/themes/${1}/theme.txt\""
}

# grub
if [ "${flg_Grub}" -eq 1 ] && pkg_installed grub-common && [ -f /boot/grub/grub.cfg ]; then
    print_log -sec "bootloader" -b "detected :: " "grub..."

    if [ ! -f /etc/default/grub.hyde.bkp ] && [ ! -f /boot/grub/grub.hyde.bkp ]; then
        [ "${flg_DryRun}" -eq 1 ] || sudo cp /etc/default/grub /etc/default/grub.hyde.bkp
        [ "${flg_DryRun}" -eq 1 ] || sudo cp /boot/grub/grub.cfg /boot/grub/grub.hyde.bkp

        # Only if the nvidia installation doesn't skip
        if nvidia_detect; then
            if [ ${flg_Nvidia} -eq 1 ]; then
                print_log -g "[bootloader] " -b "configure :: " "nvidia detected, adding nvidia_drm.modeset=1 to boot option..."
                gcld=$(grep "^GRUB_CMDLINE_LINUX_DEFAULT=" "/etc/default/grub" | cut -d'"' -f2 | sed 's/\b nvidia_drm.modeset=.\b//g')
                [ "${flg_DryRun}" -eq 1 ] || sudo sed -i "/^GRUB_CMDLINE_LINUX_DEFAULT=/c\GRUB_CMDLINE_LINUX_DEFAULT=\"${gcld} nvidia_drm.modeset=1\"" /etc/default/grub
                grub_changed=1
            else
                print_log -g "[bootloader] " -b "skip :: " "nvidia detected, skipping nvidia_drm.modeset=1 to boot option..."
            fi
        fi

        print_log -g "[bootloader] " "Select grub theme:" -y "\n[1]" -y " Retroboot (dark)" -y "\n[2]" -y " Pochita (light)"
        read -r -p " :: Press enter to skip grub theme <or> Enter option number : " grubopt
        case ${grubopt} in
        1) grubtheme="Retroboot" ;;
        2) grubtheme="Pochita" ;;
        *) grubtheme="None" ;;
        esac

        if [ "${grubtheme}" == "None" ]; then
            print_log -g "[bootloader] " -b "skip :: " "grub theme selection skipped..."
            echo ""
        else
            print_log -g "[bootloader] " -b "set :: " "grub theme // ${grubtheme}"
            echo ""
            if [ "${flg_DryRun}" -ne 1 ]; then
                install_grub_theme "${grubtheme}"
                set_grub_key GRUB_DEFAULT saved
                set_grub_key GRUB_GFXMODE "1280x1024x32,auto"
                set_grub_key GRUB_SAVEDEFAULT true
            fi
            grub_changed=1
        fi

        # Regenerate once for either change; the nvidia parameter alone used to
        # be written without ever reaching grub.cfg when no theme was picked.
        # update-grub is Debian's wrapper around grub-mkconfig.
        if [ "${grub_changed:-0}" -eq 1 ] && [ "${flg_DryRun}" -ne 1 ]; then
            sudo update-grub
        fi

    else
        print_log -y "[bootloader] " -b "exist :: " "grub is already configured..."

        # Older versions of this script installed the theme under /usr/share.
        grubtheme="$(sed -n 's|^GRUB_THEME="\{0,1\}/usr/share/grub/themes/\([^/"]*\)/theme.txt"\{0,1\}$|\1|p' /etc/default/grub)"
        if [ -n "${grubtheme}" ] && [ -f "${cloneDir}/Source/arcs/Grub_${grubtheme}.tar.gz" ]; then
            print_log -g "[bootloader] " -b "move :: " "grub theme // ${grubtheme} to /boot/grub/themes"
            if [ "${flg_DryRun}" -ne 1 ]; then
                install_grub_theme "${grubtheme}" && sudo update-grub
            fi
        fi
    fi
fi

# systemd-boot
if pkg_installed systemd && nvidia_detect && [ "$(bootctl status 2>/dev/null | awk '{if ($1 == "Product:") print $2}')" == "systemd-boot" ]; then
    print_log -sec "bootloader" -stat "detected" "systemd-boot"

    if [ "$(find /boot/loader/entries/ -type f -name '*.conf.hyde.bkp' 2>/dev/null | wc -l)" -ne "$(find /boot/loader/entries/ -type f -name '*.conf' 2>/dev/null | wc -l)" ]; then
        print_log -g "[bootloader] " -b " :: " "nvidia detected, adding nvidia_drm.modeset=1 to boot option..."
        if [[ "${flg_DryRun}" -ne 1 ]]; then
            find /boot/loader/entries/ -type f -name "*.conf" | while read -r imgconf; do
                sudo cp "${imgconf}" "${imgconf}.hyde.bkp"
                sdopt=$(grep -w "^options" "${imgconf}" | sed 's/\b quiet\b//g' | sed 's/\b splash\b//g' | sed 's/\b nvidia_drm.modeset=.\b//g')
                sudo sed -i "/^options/c${sdopt} quiet splash nvidia_drm.modeset=1" "${imgconf}"
            done
        fi
    else
        print_log -y "[bootloader] " -stat "skipped" "systemd-boot is already configured..."
    fi
fi
