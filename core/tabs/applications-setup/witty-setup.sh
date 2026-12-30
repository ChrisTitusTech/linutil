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

    checkCommandRequirements "sha256sum tar"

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
    tar -xzf "${tmp_dir}/${asset}" -C "$tmp_dir"

    "$ESCALATION_TOOL" install -Dm755 "${tmp_dir}/witty/bin/witty" /usr/local/bin/witty
    for subdir in lib include share; do
        if [ -d "${tmp_dir}/witty/${subdir}" ]; then
            "$ESCALATION_TOOL" mkdir -p "/usr/local/${subdir}"
            "$ESCALATION_TOOL" cp -a "${tmp_dir}/witty/${subdir}/." "/usr/local/${subdir}/"
        fi
    done

    if command_exists ldconfig; then
        "$ESCALATION_TOOL" ldconfig
    fi
}

checkEnv
installWitty
