#!/bin/sh -e

# Sourced by arch/nvidia-drivers.sh and gpu-driver.sh, after common-script.sh.

# Prints the driver that supports every NVIDIA GPU in the given lspci lines: open, 580xx or unsupported.
# Refer https://nouveau.freedesktop.org/CodeNames.html for model code names
nvidiaDriverBranch() {
    models=$(printf "%s\n" "$1" | sed -n 's/.*NVIDIA Corporation \([[:upper:]][[:upper:]]\).*/\1/p')
    legacy=false
    blackwell=false

    [ -n "$models" ] || { echo "unsupported"; return 0; }

    for model in $models; do
        case "$model" in
            GM | GP | GV) legacy=true ;;
            TU | GA | AD) ;;
            GB) blackwell=true ;;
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

# Arch only ships the open kernel modules now (Turing and newer). Maxwell, Pascal and Volta need the 580xx branch from the AUR.
# Refer https://archlinux.org/news/nvidia-590-driver-drops-pascal-support-main-packages-switch-to-open-kernel-modules/
installNvidia580xx() {
    legacy_packages="nvidia-580xx-dkms nvidia-580xx-utils"

    # The official packages conflict with 580xx and have to go first.
    official_packages=$("$PACKAGER" -Qq | grep -Ex 'nvidia(-open)?(-dkms|-lts)?|nvidia-utils|opencl-nvidia|lib32-nvidia-utils|lib32-opencl-nvidia|linux-.*-nvidia(-open)?' || true)

    for package in $official_packages; do
        case "$package" in
            opencl-nvidia) legacy_packages="$legacy_packages opencl-nvidia-580xx" ;;
            lib32-nvidia-utils) legacy_packages="$legacy_packages lib32-nvidia-580xx-utils" ;;
            lib32-opencl-nvidia) legacy_packages="$legacy_packages lib32-opencl-nvidia-580xx" ;;
        esac
    done

    if [ -n "$official_packages" ]; then
        printf "%b\n" "${YELLOW}Removing the official NVIDIA packages, they do not support this GPU...${RC}"
        # -dd keeps packages that need nvidia-utils, nvidia-580xx-utils provides it again.
        # shellcheck disable=SC2086
        if ! "$ESCALATION_TOOL" "$PACKAGER" -Rdd --noconfirm $official_packages; then
            printf "%b\n" "${RED}Failed to remove the official NVIDIA packages. Aborting.${RC}"
            return 1
        fi
    fi

    # shellcheck disable=SC2086
    if ! "$AUR_HELPER" -S --needed --noconfirm $legacy_packages; then
        printf "%b\n" "${RED}Failed to install the 580xx driver. Install it before rebooting: ${AUR_HELPER} -S ${legacy_packages}${RC}"
        return 1
    fi
}
