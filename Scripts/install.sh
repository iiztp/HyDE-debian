#!/usr/bin/env bash
# shellcheck disable=SC2154
#|---/ /+--------------------------+---/ /|#
#|--/ /-| Main installation script |--/ /-|#
#|-/ /--| Prasanth Rangan          |-/ /--|#
#|/ /---+--------------------------+/ /---|#

cat <<"EOF"

-------------------------------------------------
                 _  _      ___  ___
                | || |_  _|   \| __|
                | __ | || | |) | _|
                |_||_|\_, |___/|___|
                      |__/
-------------------------------------------------

EOF

#--------------------------------#
# import variables and functions #
#--------------------------------#
scrDir="$(dirname "$(realpath "$0")")"
# shellcheck disable=SC1091
if ! source "${scrDir}/global_fn.sh"; then
	echo "Error: unable to source global_fn.sh..."
	exit 1
fi

#------------------#
# evaluate options #
#------------------#
flg_Install=0
flg_Restore=0
flg_Service=0
flg_DryRun=0
flg_Shell=0
flg_Nvidia=1
flg_ThemeInstall=1

while getopts idrstmnh RunStep; do
	case $RunStep in
	i) flg_Install=1 ;;
	d)
		flg_Install=1
		export use_default="--noconfirm"
		;;
	r) flg_Restore=1 ;;
	s) flg_Service=1 ;;
	n)
		# shellcheck disable=SC2034
		export flg_Nvidia=0
		print_log -r "[nvidia] " -b "Ignored :: " "skipping Nvidia actions"
		;;
	h)
		# shellcheck disable=SC2034
		export flg_Shell=1
		print_log -r "[shell] " -b "Reevaluate :: " "shell options"
		;;
	t) flg_DryRun=1 ;;
	m) flg_ThemeInstall=0 ;;
	*)
		cat <<EOF
Usage: $0 [options] [custom package list]
            i : [i]nstall hyprland without configs
            d : install hyprland [d]efaults without configs, without asking
            r : [r]estore config files
            s : enable system [s]ervices
            n : ignore/[n]o [n]vidia actions (-irsn to ignore nvidia)
            h : re-evaluate S[h]ell
            m : no the[m]e reinstallations
            t : [t]est run without executing (-irst to dry run all)

NOTE:
        running without args is equivalent to -irs
        to ignore nvidia, run -irsn
        a custom package list (one apt package per line) is installed with -i

WRONG:
        install.sh -n # This will not work

EOF
		exit 1
		;;
	esac
done

# Only export that are used outside this script
HYDE_LOG="$(date +'%y%m%d_%Hh%Mm%Ss')"
export flg_DryRun flg_Nvidia flg_Shell flg_Install flg_ThemeInstall HYDE_LOG

if [ "${flg_DryRun}" -eq 1 ]; then
	print_log -n "[test-run] " -b "enabled :: " "Testing without executing"
elif [ $OPTIND -eq 1 ]; then
	flg_Install=1
	flg_Restore=1
	flg_Service=1
fi

#---------------------------------#
# proprietary nvidia driver: ask  #
#---------------------------------#
# Opt-in: the driver replaces nouveau and builds a DKMS module (which Secure
# Boot must sign), and install_pre.sh adds nvidia_drm.modeset=1 for it. A "no"
# (the default, and the answer under -d) turns every nvidia action off.
if [ ${flg_Install} -eq 1 ] && [ "${flg_Nvidia}" -eq 1 ] && nvidia_detect; then
	nvidia_answer=""
	if [ -z "${use_default:-}" ]; then
		read -r -p " :: NVIDIA GPU detected. Install the proprietary driver (nvidia-driver, non-free)? [y/N] " nvidia_answer
	fi
	if [[ "${nvidia_answer}" != [Yy] ]]; then
		export flg_Nvidia=0
		print_log -y "[nvidia] " -b "skip :: " "keeping the current driver ($(lspci -k | grep -A3 -i nvidia | awk -F': ' '/in use/{print $2; exit}'))"
	fi
fi

#--------------------#
# pre-install script #
#--------------------#
if [ ${flg_Install} -eq 1 ] && [ ${flg_Restore} -eq 1 ]; then
	cat <<"EOF"
                _         _       _ _
 ___ ___ ___   |_|___ ___| |_ ___| | |
| . |  _| -_|  | |   |_ -|  _| .'| | |
|  _|_| |___|  |_|_|_|___|_| |__,|_|_|
|_|

EOF

	"${scrDir}/install_pre.sh"
fi

#------------#
# installing #
#------------#
if [ ${flg_Install} -eq 1 ]; then
	cat <<"EOF"

 _         _       _ _ _
|_|___ ___| |_ ___| | |_|___ ___
| |   |_ -|  _| .'| | | |   | . |
|_|_|_|___|_| |__,|_|_|_|_|_|_  |
                            |___|

EOF

	#----------------------------------------#
	# prepare the user + driver package list #
	#----------------------------------------#
	# install_pkg.sh installs pkg_deps/pkg_core/pkg_wm/pkg_extra itself; this
	# list only carries what depends on the run: the user's own list and the
	# nvidia driver.
	shift $((OPTIND - 1))
	custom_pkg=$1
	echo "#user packages" >"${scrDir}/install_pkg.lst"
	trap 'mkdir -p "${cacheDir}/logs/${HYDE_LOG}" && mv "${scrDir}/install_pkg.lst" "${cacheDir}/logs/${HYDE_LOG}/install_pkg.lst"' EXIT

	if [ -n "${custom_pkg}" ] && [ -f "${custom_pkg}" ]; then
		cat "${custom_pkg}" >>"${scrDir}/install_pkg.lst"
	fi

	#--------------------------------#
	# add nvidia drivers to the list #
	#--------------------------------#
	# nvidia-db names Arch packages; Debian's nvidia-driver metapackage picks
	# the kernel module itself and needs the non-free component enabled.
	# flg_Nvidia is only still 1 here when the user said yes above.
	if nvidia_detect; then
		if [ ${flg_Nvidia} -eq 1 ]; then
			{
				echo "linux-headers-$(uname -r)"
				echo "nvidia-driver"
				echo "firmware-misc-nonfree"
			} >>"${scrDir}/install_pkg.lst"
		else
			print_log -warn "Nvidia" "Nvidia GPU detected but ignored..."
		fi
	fi
	nvidia_detect --verbose

	#--------------------------------#
	# install packages from the list #
	#--------------------------------#
	"${scrDir}/install_pkg.sh" "${scrDir}/install_pkg.lst"

	#--------------------------------#
	# Change default shell to fish   #
	#--------------------------------#
	FISH_PATH="$(command -v fish || true)"
	if [ -z "${FISH_PATH}" ]; then
		print_log -warn "shell" "fish is not installed, keeping the current login shell"
	elif [ "$(login_shell || true)" = "fish" ]; then
		print_log -y "[shell] " -b "skip :: " "fish is already the login shell"
	elif [ "${flg_DryRun}" -eq 1 ]; then
		print_log -y "[shell] " -b "dry-run :: " "Would make ${FISH_PATH} the login shell"
	else
		if ! shell_listed "${FISH_PATH}"; then
			echo "Adding ${FISH_PATH} to /etc/shells..."
			echo "${FISH_PATH}" | sudo tee -a /etc/shells >/dev/null
		fi
		echo "Changing default shell to fish..."
		chsh -s "${FISH_PATH}" || print_log -warn "shell" "chsh failed, run: chsh -s ${FISH_PATH}"
	fi
fi

#---------------------------#
# restore my custom configs #
#---------------------------#
if [ ${flg_Restore} -eq 1 ]; then
	cat <<"EOF"

             _           _
 ___ ___ ___| |_ ___ ___|_|___ ___
|  _| -_|_ -|  _| . |  _| |   | . |
|_| |___|___|_| |___|_| |_|_|_|_  |
                              |___|

EOF

	if [ "${flg_DryRun}" -ne 1 ] && [ -n "$HYPRLAND_INSTANCE_SIGNATURE" ]; then
		# The Lua config parser rejects `hyprctl keyword`.
		hyprctl eval 'hl.config({misc={disable_autoreload=true}})' -q 2>/dev/null ||
			hyprctl keyword misc:disable_autoreload 1 -q 2>/dev/null || :
	fi

	"${scrDir}/restore_fnt.sh"
	"${scrDir}/restore_cfg.sh"
	"${scrDir}/restore_thm.sh"

	# HyDE's Lua scripts (selectors, open, batterynotify, ...) need the rocks
	# this installs (lgi, argparse, dkjson, ...).
	if [ "${flg_DryRun}" -eq 1 ]; then
		print_log -y "[LUA] " -b "dry-run :: " "Would setup Lua environment"
	elif python3 "${cloneDir}/Configs/.local/lib/hyde/pyutils/lua_env.py" create; then
		print_log -g "[LUA] " -b "complete :: " "Environment setup complete"
	else
		print_log -err "[LUA] " -crit "ERROR" "Failed to create the Lua environment"
		lua_failed=1
	fi

	print_log -g "[generate] " "cache ::" "Wallpapers..."
	if [ "${flg_DryRun}" -ne 1 ]; then
		# theme.switch.sh sources "$LIB_DIR/hyde/globalcontrol.sh" and
		# "$SHARE_DIR/hyde/env-theme" unconditionally; without hyde-shell
		# init both were empty and both sources failed.
		export LIB_DIR="$HOME/.local/lib"
		export SHARE_DIR="$HOME/.local/share"
		export PATH="$HOME/.local/lib/hyde:$HOME/.local/bin:${PATH}"
		export HYDE_SHELL_INIT=1
		# shellcheck disable=SC1091
		if ! source "$HOME/.local/lib/hyde/globalcontrol.sh"; then
			print_log -err "[theme] " -crit "ERROR" "HyDE environment could not be initialized"
			theme_failed=1
		fi
		if ! "$HOME/.local/lib/hyde/wallpaper/cache.sh" commence -t ""; then
			print_log -err "[theme] " -crit "ERROR" "Wallpaper cache was not generated"
			theme_failed=1
		fi
		if ! "$HOME/.local/lib/hyde/theme.switch.sh" -q; then
			print_log -err "[theme] " -crit "ERROR" "Theme colour state was not generated"
			theme_failed=1
		fi
		if ! python3 "$HOME/.local/lib/hyde/waybar.py" --update; then
			print_log -err "[theme] " -crit "ERROR" "Waybar configuration was not updated"
			theme_failed=1
		fi
		echo "[install] reload :: Hyprland"
	fi

fi

#---------------------#
# post-install script #
#---------------------#
if [ ${flg_Install} -eq 1 ] && [ ${flg_Restore} -eq 1 ]; then
	cat <<"EOF"

             _      _         _       _ _
 ___ ___ ___| |_   |_|___ ___| |_ ___| | |
| . | . |_ -|  _|  | |   |_ -|  _| .'| | |
|  _|___|___|_|    |_|_|_|___|_| |__,|_|_|
|_|

EOF

	"${scrDir}/install_pst.sh"
fi

#---------------------------#
# run migrations            #
#---------------------------#
if [ ${flg_Restore} -eq 1 ]; then

	migrationDir="${scrDir}/migrations"

	if [ ! -d "${migrationDir}" ]; then
		print_log -warn "Migrations" "Directory not found: ${migrationDir}"
	fi

	echo "Running migrations from: ${migrationDir}"

	# Every migration not yet recorded runs once, in version order. Only the
	# newest one used to run, so an upgrade that skipped a release never got
	# the migrations in between.
	if [ "${flg_DryRun}" -eq 1 ]; then
		print_log -y "[migration] " -b "dry-run :: " "Would run pending migrations"
	else
		migrationStateFile="${XDG_STATE_HOME:-${HOME}/.local/state}/hyde/migration/applied"
		run_pending_migrations "${migrationDir}" "${migrationStateFile}"
	fi

fi

#------------------------#
# enable system services #
#------------------------#
if [ ${flg_Service} -eq 1 ]; then
	cat <<"EOF"

                 _
 ___ ___ ___ _ _|_|___ ___ ___
|_ -| -_|  _| | | |  _| -_|_ -|
|___|___|_|  \_/|_|___|___|___|

EOF

	"${scrDir}/restore_svc.sh"
fi

# Reported here rather than where it happened, so the steps after it still ran.
if [ "${theme_failed:-0}" -ne 0 ] || [ "${lua_failed:-0}" -ne 0 ]; then
	[ "${lua_failed:-0}" -ne 0 ] && print_log -err "[LUA] " -crit "ERROR" "HyDE's Lua scripts will fail without their rocks. Fix the error above, then run: python3 ~/.local/lib/hyde/pyutils/lua_env.py create"
	[ "${theme_failed:-0}" -ne 0 ] && print_log -err "[theme] " -crit "ERROR" "The theme state is incomplete, so the session would start without colours. Deal with the failures reported above and run the restore again."
	print_log -b "Log" " :: " -y "View logs at ${cacheDir}/logs/${HYDE_LOG}"
	exit 1
fi

if [ $flg_Install -eq 1 ]; then
	echo ""
	print_log -g "Installation" " :: " "COMPLETED!"
fi
print_log -b "Log" " :: " -y "View logs at ${cacheDir}/logs/${HYDE_LOG}"
if [ $flg_Install -eq 1 ] ||
	[ $flg_Restore -eq 1 ] ||
	[ $flg_Service -eq 1 ] &&
	[ $flg_DryRun -ne 1 ]; then

	if [[ -z "${HYPRLAND_CONFIG:-}" ]] || [[ ! -f "${HYPRLAND_CONFIG}" ]]; then
		print_log -warn "Hyprland config not found! Might be a new install or upgrade."
		print_log -warn "Please reboot the system to apply new changes."
	fi

	print_log -stat "HyDE" "It is not recommended to use newly installed or upgraded HyDE without rebooting the system. Do you want to reboot the system? (y/N)"
	read -r answer

	if [[ "$answer" == [Yy] ]]; then
		echo "Rebooting system"
		systemctl reboot
	else
		echo "The system will not reboot"
	fi
fi
