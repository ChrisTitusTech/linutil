#!/bin/sh -e

# Sourced by arch/nvidia-drivers.sh and gpu-driver.sh, after common-script.sh.

# Prints the driver that supports every NVIDIA GPU in the given lspci lines: open, 580xx or unsupported.
# Refer https://nouveau.freedesktop.org/CodeNames.html for model code names
nvidiaDriverBranch() {
    models=$(printf "%s\n" "$1" | sed -n 's/.*NVIDIA Corporation \([^ ]*\).*/\1/p')
    legacy=false
    blackwell=false

    [ -n "$models" ] || { echo "unsupported"; return 0; }

    for model in $models; do
        case "$model" in
            GM[0-9]* | GP[0-9]* | GV[0-9]*) legacy=true ;;
            TU[0-9]* | GA[0-9]* | AD[0-9]*) ;;
            GB[0-9]*) blackwell=true ;;
            *) echo "unsupported"; return 0 ;;
        esac
    done

    if [ "$legacy" = false ]; then
        echo "open"
    elif [ "$blackwell" = false ]; then
        echo "580xx"
    else
        # Blackwell only works with the open modules, which do not support the older card.
        echo "unsupported"
    fi
}

# DKMS can only build the module for kernels that have their headers installed.
installKernelHeaders() {
    for modules in /usr/lib/modules/*/; do
        [ -f "${modules}pkgbase" ] || continue
        [ -e "${modules}build/Makefile" ] && continue

        headers="$(cat "${modules}pkgbase")-headers"
        printf "%b\n" "${CYAN}Installing ${headers}...${RC}"
        "$ESCALATION_TOOL" "$PACKAGER" -S --needed --noconfirm "$headers" || true

        if [ ! -e "${modules}build/Makefile" ]; then
            printf "%b\n" "${RED}No matching headers for the kernel in ${modules}. Update your system, reboot and try again.${RC}"
            return 1
        fi
    done
}

# DKMS runs in a pacman hook, and pacman succeeds even if the module does not build.
# Usage: isNvidiaModuleBuilt <dkms package>
isNvidiaModuleBuilt() {
    version=$("$PACKAGER" -Q "$1" | sed 's/^[^ ]* //; s/^[0-9]*://; s/-[^-]*$//')
    for modules in /usr/lib/modules/*/; do
        [ -f "${modules}pkgbase" ] || continue
        [ "$(modinfo -k "$(basename "$modules")" -F version nvidia 2>/dev/null)" = "$version" ] || return 1
    done
}

# Builds the module if the pacman hook did not. Call it after the packages are installed.
# Exits instead of returning, because callers report a failure as "no changes".
# Usage: ensureNvidiaModule <dkms package>
ensureNvidiaModule() {
    if ! isNvidiaModuleBuilt "$1"; then
        printf "%b\n" "${YELLOW}Building the missing nvidia module...${RC}"
        installKernelHeaders || exit 1
        for modules in /usr/lib/modules/*/; do
            [ -f "${modules}pkgbase" ] || continue
            "$ESCALATION_TOOL" dkms autoinstall -k "$(basename "$modules")" || true
        done

        if ! isNvidiaModuleBuilt "$1"; then
            printf "%b\n" "${RED}The nvidia packages are installed, but the kernel module failed to build.${RC}"
            printf "%b\n" "${RED}Do not reboot yet. Check /var/lib/dkms/nvidia/*/build/make.log, then run this script again.${RC}"
            exit 1
        fi
        rebuildInitramfs
    fi
    printf "%b\n" "${GREEN}The nvidia kernel module is installed.${RC}"
}

# The pacman hook built the initramfs while the module was missing, and dkms does not rebuild it.
rebuildInitramfs() {
    if ! command_exists mkinitcpio; then
        printf "%b\n" "${YELLOW}Rebuild your initramfs before rebooting if it loads the nvidia module early.${RC}"
        return 0
    fi

    printf "%b\n" "${YELLOW}Rebuilding the initramfs...${RC}"
    if ! "$ESCALATION_TOOL" mkinitcpio -P; then
        printf "%b\n" "${RED}Failed to rebuild the initramfs. Do not reboot yet. Fix the error above, then run mkinitcpio -P as root.${RC}"
        exit 1
    fi
}

# Usage: installNvidiaOpen [extra packages]
installNvidiaOpen() {
    installKernelHeaders || return 1
    "$ESCALATION_TOOL" "$PACKAGER" -S --needed --noconfirm nvidia-open-dkms nvidia-utils "$@" || return 1
    ensureNvidiaModule nvidia-open-dkms
}

# Usage: buildAurPackage <directory> <pkgbase>
buildAurPackage() {
    git clone --depth=1 "https://aur.archlinux.org/$2.git" "$1/$2" &&
        (cd "$1/$2" && PKGDEST="$1" makepkg -s --noconfirm --nosign)
}

# makepkg refuses to run as root. An installed driver only needs the module check, which works as root.
checkNvidia580xxUser() {
    if [ "$(id -u)" -eq 0 ] && ! "$PACKAGER" -Qq nvidia-580xx-dkms >/dev/null 2>&1; then
        printf "%b\n" "${RED}The nvidia 580xx driver is built from the AUR, which does not work as root. Run this script again as a regular user.${RC}"
        return 1
    fi
}

# Arch only ships the open kernel modules now (Turing and newer). Maxwell, Pascal and Volta need the 580xx branch from the AUR.
# Refer https://archlinux.org/news/nvidia-590-driver-drops-pascal-support-main-packages-switch-to-open-kernel-modules/
installNvidia580xx() {
    if "$PACKAGER" -Qq nvidia-580xx-dkms >/dev/null 2>&1; then
        ensureNvidiaModule nvidia-580xx-dkms
        return 0
    fi

    checkNvidia580xxUser || return 1
    "$ESCALATION_TOOL" "$PACKAGER" -S --needed --noconfirm base-devel git || return 1
    installKernelHeaders || return 1

    mkdir -p "$HOME/.cache" || return 1
    build_dir=$(mktemp -d "$HOME/.cache/linutil-nvidia.XXXXXX") || return 1
    status=0
    replaceWithNvidia580xx "$build_dir" || status=1
    rm -rf "$build_dir"

    if [ "$status" -ne 0 ]; then
        printf "%b\n" "${RED}Failed to install the nvidia 580xx driver. The installed driver was not changed.${RC}"
        return 1
    fi
    ensureNvidiaModule nvidia-580xx-dkms
}

replaceWithNvidia580xx() {
    buildAurPackage "$1" nvidia-580xx-utils || return 1
    set -- "$1" "$1"/nvidia-580xx-dkms-[0-9]*.pkg.tar* "$1"/nvidia-580xx-utils-[0-9]*.pkg.tar*

    if "$PACKAGER" -Qq opencl-nvidia >/dev/null 2>&1; then
        set -- "$@" "$1"/opencl-nvidia-580xx-[0-9]*.pkg.tar*
    fi
    if "$PACKAGER" -Qq | grep -Eqx 'lib32-(nvidia-utils|opencl-nvidia)'; then
        buildAurPackage "$1" lib32-nvidia-580xx-utils || return 1
    fi
    if "$PACKAGER" -Qq lib32-nvidia-utils >/dev/null 2>&1; then
        set -- "$@" "$1"/lib32-nvidia-580xx-utils-[0-9]*.pkg.tar*
    fi
    if "$PACKAGER" -Qq lib32-opencl-nvidia >/dev/null 2>&1; then
        set -- "$@" "$1"/lib32-opencl-nvidia-580xx-[0-9]*.pkg.tar*
    fi
    shift

    # --ask 4 accepts replacing the conflicting official packages, --noconfirm alone would refuse.
    # Everything happens in one transaction, so the old driver stays if it fails.
    "$ESCALATION_TOOL" "$PACKAGER" -U --noconfirm --ask 4 "$@"
}
