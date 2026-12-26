#!/usr/bin/env bash
# setup_fprint.sh: enroll a fingerprint, then accept it on the login screen
# (SDDM) and for sudo. Hyprlock needs nothing here: its Fingerprint layout
# talks to fprintd directly.
#
# Asks before doing anything, and leaves PAM alone until the reader has
# recognised the finger. The password keeps working everywhere. Run by
# install_pst.sh; it can also be run on its own.

scrDir=$(dirname "$(realpath "$0")")
# shellcheck disable=SC1091,SC2154
if ! source "${scrDir}/global_fn.sh"; then
    echo "Error: unable to source global_fn.sh..."
    exit 1
fi
# global_fn.sh turns errexit on; a finger that fails to scan is not fatal.
set +e

flg_DryRun=${flg_DryRun:-0}
export log_section="fingerprint"

# SDDM sends one password and cannot offer a choice, so an empty password is what
# asks for the finger. grep succeeds when something was typed, which skips the
# reader and leaves it to common-auth, as before. Without a finger the login
# ends right there: common-auth would only add its delay for wrong passwords.
pamSddm='auth    [success=2 default=ignore]    pam_exec.so quiet expose_authtok /usr/bin/grep -qz .\nauth    sufficient    pam_fprintd.so max-tries=3 timeout=30\nauth    requisite    pam_deny.so'
# sudo asks for the finger first, then for the password. The script shows a
# fingerprint instead of pam_fprintd's text.
sudoAsk="/usr/local/libexec/sudo-fingerprint"
pamSudo="auth    sufficient    pam_exec.so quiet ${sudoAsk}"

# True when the service already accepts fingerprints, either through its own
# file or through common-auth (pam-auth-update --enable fprintd).
pam_enabled() {
    grep -qsE '^[^#]*(pam_fprintd\.so|/sudo-fingerprint$)' "/etc/pam.d/$1" /etc/pam.d/common-auth
}

# True when the lines "$2" are in the PAM service "$1", right before common-auth.
pam_current() {
    local lines
    lines="$(printf '%b' "$2")"
    [ "$(grep -s -B "$(wc -l <<<"${lines}")" '^@include common-auth' "/etc/pam.d/$1" | head -n -1)" = "${lines}" ]
}

# Adds the lines "$2" to the PAM service "$1", right before common-auth.
enable_pam() {
    local service="$1" lines="$2"
    local file="/etc/pam.d/${service}" backup="/etc/pam-${service}.backup"

    if [ ! -f "${file}" ]; then
        print_log -y "skip :: " "${service} is not installed"
        return 0
    fi
    if pam_current "${service}" "${lines}"; then
        print_log -y "skip :: " "${service} already accepts fingerprints"
        return 0
    fi
    # Lines from an earlier version of this script are replaced.
    if [ "${service}" = sddm ] && grep -q 'pam_exec\.so quiet expose_authtok /usr/bin/grep -qz \.$' "${file}"; then
        sudo sed -i -E -e '/^auth +\[success=[12] default=ignore\] +(pam_unix\.so nullok|pam_exec\.so quiet expose_authtok \/usr\/bin\/grep -qz \.)$/d' \
            -e '/^auth +sufficient +pam_fprintd\.so max-tries=[0-9]+ timeout=[0-9]+$/d' \
            -e '/^auth +requisite +pam_deny\.so$/d' "${file}" || return 1
    elif [ "${service}" = sudo ]; then
        sudo sed -i -E -e '/^auth +(sufficient|\[default=ignore\]) +pam_exec\.so quiet [^ ]*\/sudo-fingerprint$/d' \
            -e '/^auth +sufficient +pam_fprintd\.so max-tries=[0-9]+ timeout=[0-9]+$/d' "${file}" || return 1
    fi
    if pam_enabled "${service}"; then
        print_log -y "skip :: " "${service} already accepts fingerprints"
        return 0
    fi
    # Anything else than the stock layout is left for the user to edit.
    if [ "$(grep -c '^@include common-auth' "${file}")" -ne 1 ]; then
        print_log -warn "${service}" "unexpected ${file}, left unchanged"
        return 1
    fi
    if { [ -e "${backup}" ] || sudo cp -p "${file}" "${backup}"; } &&
        sudo sed -i "/^@include common-auth/i ${lines}" "${file}"; then
        print_log -g "enabled :: " "${service} (previous file: ${backup})"
    else
        print_log -err "${service}" "could not update ${file}"
        return 1
    fi
}

ask_installed() {
    cmp -s "${cloneDir}/Source/misc/sudo-fingerprint" "${sudoAsk}"
}

# It runs as root and decides who gets in: only root may be able to change it.
install_ask() {
    ask_installed || sudo install -D -o root -g root -m 755 "${cloneDir}/Source/misc/sudo-fingerprint" "${sudoAsk}"
}

# Most SDDM themes do not show what PAM asks for, so nothing tells the user to
# touch the reader. Ridgeline is made around it.
sddmThemes="/usr/share/sddm/themes"
sddmTheme="ridgeline"
sddmThemeConf="/etc/sddm.conf.d/zz-${sddmTheme}.conf"
sddmThemeUser="${sddmThemes}/${sddmTheme}/theme.conf.user"
# Lets the theme stop the reader when the user types, see Main.qml. It asks by
# writing to a file, which QML only does when told that it may.
stopUnit="ridgeline-stop"
sddmConf="[General]\nGreeterEnvironment=QML_XHR_ALLOW_FILE_WRITE=1\n\n[Theme]\nCurrent=${sddmTheme}"

# The accounts the theme offers the reader to.
theme_users() {
    sed -n 's/^fingerprintUsers=//p' "${sddmThemeUser}" 2>/dev/null | tail -n 1
}

theme_installed() {
    [ "$(cat "${sddmThemeConf}" 2>/dev/null)" = "$(printf '%b' "${sddmConf}")" ] &&
        diff -rq -x theme.conf.user "${cloneDir}/Source/sddm/${sddmTheme}" "${sddmThemes}/${sddmTheme}" &>/dev/null &&
        cmp -s "${cloneDir}/Source/sddm/${stopUnit}.path" "/etc/systemd/system/${stopUnit}.path" &&
        cmp -s "${cloneDir}/Source/sddm/${stopUnit}.service" "/etc/systemd/system/${stopUnit}.service" &&
        [[ " $(theme_users) " == *" ${USER} "* ]]
}

# Without this a password typed while the reader listens waits for its timeout.
install_stop_unit() {
    sudo install -m 644 "${cloneDir}/Source/sddm/${stopUnit}."{path,service} /etc/systemd/system/ &&
        sudo systemctl daemon-reload &&
        sudo systemctl enable --now "${stopUnit}.path"
}

install_theme() {
    local current users target="${sddmThemes}/${sddmTheme}"

    if [ ! -d "${sddmThemes}" ]; then
        print_log -y "skip :: " "sddm is not installed"
        return 0
    fi
    # Same order as SDDM reads them, the last one wins.
    current="$(cat /usr/lib/sddm/sddm.conf.d/*.conf /etc/sddm.conf.d/*.conf /etc/sddm.conf 2>/dev/null |
        sed -n 's/^Current=//p' | tail -n 1)"
    case "${current}" in
    "" | breeze | debian-theme | "${sddmTheme}") ;;
    *)
        print_log -y "skip :: " "keeping the SDDM theme ${current}, which may not show when to touch the reader"
        return 0
        ;;
    esac
    users="$(theme_users)"
    [[ " ${users} " == *" ${USER} "* ]] || users="${users:+${users} }${USER}"
    if sudo mkdir -p "${target}" "$(dirname "${sddmThemeConf}")" &&
        sudo cp -r --no-preserve=mode,ownership "${cloneDir}/Source/sddm/${sddmTheme}/." "${target}/" &&
        { grep -qs '^fingerprintUsers=' "${sddmThemeUser}" ||
            printf '[General]\nfingerprintUsers=\n' | sudo tee -a "${sddmThemeUser}" >/dev/null; } &&
        sudo sed -i "s/^fingerprintUsers=.*/fingerprintUsers=${users}/" "${sddmThemeUser}" &&
        install_stop_unit &&
        printf '%b\n' "${sddmConf}" | sudo tee "${sddmThemeConf}" >/dev/null; then
        print_log -g "enabled :: " "SDDM theme ${sddmTheme} (remove ${sddmThemeConf} to go back)"
    else
        print_log -err "sddm" "could not install the theme ${sddmTheme}"
        return 1
    fi
}

# Enrolls a finger and has it recognised once.
# sudo and an explicit user name: without them polkit wants an authentication
# agent, which a tty has not got, and sudo alone would enroll it for root.
enroll_finger() {
    local finger

    for _ in 1 2 3; do
        read -r -p " :: Finger to enroll [right-index-finger] : " finger || return 1
        finger="${finger:-right-index-finger}"
        echo " :: Touch the reader repeatedly, lifting the finger in between, until it says enroll-completed."
        if sudo fprintd-enroll -f "${finger}" "${USER}"; then
            echo " :: Touch it once more to check that it is recognised."
            sudo fprintd-verify -f "${finger}" "${USER}" && return 0
        fi
        print_log -warn "reader" "that did not work"
    done
    return 1
}

if [ "${flg_DryRun}" -eq 1 ]; then
    print_log -y "dry-run :: " "Would offer to enroll a fingerprint for login, lock screen and sudo"
    exit 0
fi
if ! command -v fprintd-enroll &>/dev/null; then
    print_log -y "skip :: " "fprintd is not installed"
    exit 0
fi
# Fails when there is no reader, or none libfprint has a driver for.
if ! enrolled="$(sudo fprintd-list "${USER}" 2>/dev/null)"; then
    print_log -y "skip :: " "no supported fingerprint reader found"
    exit 0
fi
if [ -n "${use_default:-}" ]; then
    print_log -y "skip :: " "fingerprint reader found, run ${scrDir}/setup_fprint.sh to set it up"
    exit 0
fi

if grep -q '^ - #' <<<"${enrolled}"; then
    if pam_current sddm "${pamSddm}" && pam_current sudo "${pamSudo}" && ask_installed && theme_installed; then
        print_log -y "skip :: " "fingerprint login is already set up"
        exit 0
    fi
    read -r -p " :: A fingerprint is already enrolled. Use it for login and sudo? [y/N] " answer
    [[ "${answer}" == [Yy] ]] || exit 0
else
    read -r -p " :: Fingerprint reader found. Use it for login, lock screen and sudo? [y/N] " answer
    [[ "${answer}" == [Yy] ]] || exit 0
    if ! enroll_finger; then
        print_log -err "reader" "no finger was recognised, login and sudo keep asking for the password only"
        exit 1
    fi
fi

failed=0
enable_pam sddm "${pamSddm}" || failed=1
install_ask || failed=1
enable_pam sudo "${pamSudo}" || failed=1
install_theme || failed=1
print_log -b "login :: " "touch the reader, or type your password: the login screen takes both"
print_log -b "note :: " "a fingerprint cannot unlock the keyring or an encrypted disk, those still ask for a password"
exit "${failed}"
