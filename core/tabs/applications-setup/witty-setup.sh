#!/bin/sh -e

. ../common-script.sh

WITTY_VERSION="0.0.14"

installWitty() {
    if command_exists witty; then
        printf "%b\n" "${GREEN}Witty is already installed.${RC}"
        return 0
    fi

    printf "%b\n" "${YELLOW}Installing Witty...${RC}"
    if [ "$PACKAGER" = "pacman" ]; then
        "$AUR_HELPER" -S --needed --noconfirm witty-bin
        return 0
    fi

    checkCommandRequirements "sha256sum tar ldd"

    if ! command_exists getconf; then
        printf "%b\n" "${RED}Witty release binaries require glibc 2.38+ (getconf not found to verify).${RC}"
        exit 1
    fi

    glibc_info=$(getconf GNU_LIBC_VERSION 2>/dev/null || true)
    case "$glibc_info" in
        glibc\ *)
            glibc_ver=${glibc_info#glibc }
            glibc_major=${glibc_ver%%.*}
            glibc_rest=${glibc_ver#*.}
            glibc_minor=${glibc_rest%%.*}
            if [ "$glibc_major" -lt 2 ] || { [ "$glibc_major" -eq 2 ] && [ "$glibc_minor" -lt 38 ]; }; then
                printf "%b\n" "${RED}Witty release binaries require glibc 2.38 or newer (found ${glibc_ver}).${RC}"
                exit 1
            fi
            ;;
        *)
            printf "%b\n" "${RED}Witty release binaries require glibc 2.38+ (unsupported libc: ${glibc_info:-unknown}).${RC}"
            exit 1
            ;;
    esac

    case "$ARCH" in
        x86_64)
            asset="witty-linux-x86_64.tar.gz"
            expected_sha256="0fc7c46680d50e0da9ca8bb0bf20cac2fc229d27ad632517d73fb8e3f9e12d69"
            ;;
        aarch64)
            asset="witty-linux-aarch64.tar.gz"
            expected_sha256="4a36d2f47b25587bba40fc6a3edbc8ca866166b730e85c84302e3ad1b074f56d"
            ;;
        *)
            printf "%b\n" "${RED}Unsupported architecture for Witty: ${ARCH}${RC}"
            exit 1
            ;;
    esac

    tmp_dir=$(mktemp -d)
    trap 'rm -rf "$tmp_dir"' EXIT INT TERM

    url="https://github.com/witty-terminal/witty/releases/download/${WITTY_VERSION}/${asset}"
    curl -fSL -o "${tmp_dir}/${asset}" "$url"

    printf "%s  %s\n" "$expected_sha256" "${tmp_dir}/${asset}" | sha256sum -c -
    (umask 022; tar -xzf "${tmp_dir}/${asset}" -C "$tmp_dir")

    missing_libs=$(LD_LIBRARY_PATH="${tmp_dir}/witty/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" ldd "${tmp_dir}/witty/bin/witty" 2>&1 | grep 'not found' || true)
    if [ -n "$missing_libs" ]; then
        printf "%b\n" "${RED}Missing runtime libraries required by Witty:${RC}"
        printf "%s\n" "$missing_libs"
        exit 1
    fi

    for subdir in lib include share; do
        if [ -d "${tmp_dir}/witty/${subdir}" ]; then
            "$ESCALATION_TOOL" mkdir -p "/usr/local/${subdir}"
            tar -C "${tmp_dir}/witty/${subdir}" -cf - . | "$ESCALATION_TOOL" tar --no-same-owner --no-overwrite-dir -C "/usr/local/${subdir}" -xf -
        fi
    done

    if command_exists ldconfig; then
        "$ESCALATION_TOOL" ldconfig
    fi

    "$ESCALATION_TOOL" install -Dm755 -o root -g root "${tmp_dir}/witty/bin/witty" /usr/local/bin/witty
}

checkEnv
installWitty
