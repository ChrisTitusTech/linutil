#!/bin/sh -e

. ../common-script.sh

ML4W_INSTALLER_TAG="0.3.1"
ML4W_INSTALLER_REPO="https://github.com/mylinuxforwork/ml4w-dotfiles-installer.git"
ML4W_STABLE_PROFILE="https://raw.githubusercontent.com/mylinuxforwork/dotfiles/main/hyprland-dotfiles-stable.dotinst"
ML4W_ROLLING_PROFILE="https://raw.githubusercontent.com/mylinuxforwork/dotfiles/main/hyprland-dotfiles.dotinst"

installBaseDeps() {
    printf "%b\n" "${YELLOW}Installing ML4W prerequisites (git, make, curl, jq)...${RC}"
    case "$PACKAGER" in
        pacman)
            "$ESCALATION_TOOL" "$PACKAGER" -S --needed --noconfirm git make curl jq
            ;;
        dnf)
            "$ESCALATION_TOOL" "$PACKAGER" install -y git make curl jq
            ;;
        zypper)
            "$ESCALATION_TOOL" "$PACKAGER" --non-interactive install git make curl jq
            ;;
        apt-get | nala)
            "$ESCALATION_TOOL" "$PACKAGER" update
            "$ESCALATION_TOOL" "$PACKAGER" install -y git make curl jq
            ensureUbuntuGum
            ;;
        *)
            printf "%b\n" "${RED}ML4W Dotfiles supports Arch (pacman), Fedora (dnf), Ubuntu (apt-get/nala), and openSUSE (zypper). Unsupported package manager: ${PACKAGER}.${RC}"
            exit 1
            ;;
    esac
}

ensureUbuntuGum() {
    if command_exists gum; then
        return 0
    fi

    if apt-cache show gum > /dev/null 2>&1; then
        "$ESCALATION_TOOL" "$PACKAGER" install -y gum
        return 0
    fi

    printf "%b\n" "${YELLOW}Adding Charm APT repository for gum...${RC}"
    "$ESCALATION_TOOL" "$PACKAGER" install -y ca-certificates gnupg

    if [ ! -s /etc/apt/keyrings/charm.gpg ]; then
        CHARM_TMP_DIR=$(mktemp -d -t charm-gpg-XXXXXX)
        trap 'rm -rf "$CHARM_TMP_DIR"' EXIT INT TERM
        "$ESCALATION_TOOL" mkdir -p /etc/apt/keyrings
        curl -fsSL --retry 3 --retry-delay 2 https://repo.charm.sh/apt/gpg.key -o "$CHARM_TMP_DIR/charm.asc"
        gpg --batch --dearmor -o "$CHARM_TMP_DIR/charm.gpg" "$CHARM_TMP_DIR/charm.asc"
        "$ESCALATION_TOOL" install -m 0644 "$CHARM_TMP_DIR/charm.gpg" /etc/apt/keyrings/charm.gpg
        rm -rf "$CHARM_TMP_DIR"
        trap - EXIT INT TERM
    fi

    if [ ! -s /etc/apt/sources.list.d/charm.list ]; then
        printf "%s\n" "deb [signed-by=/etc/apt/keyrings/charm.gpg] https://repo.charm.sh/apt/ * *" | "$ESCALATION_TOOL" tee /etc/apt/sources.list.d/charm.list > /dev/null
    fi

    "$ESCALATION_TOOL" "$PACKAGER" update
    "$ESCALATION_TOOL" "$PACKAGER" install -y gum
}

installDotfilesInstaller() {
    if command_exists ml4w-dotfiles-installer; then
        printf "%b\n" "${GREEN}ml4w-dotfiles-installer is already installed.${RC}"
        return 0
    fi

    TEMP_DIR=$(mktemp -d -t ml4w-installer-XXXXXX)
    trap 'rm -rf "$TEMP_DIR"' EXIT INT TERM

    printf "%b\n" "${CYAN}Cloning ML4W Dotfiles Installer ${ML4W_INSTALLER_TAG}...${RC}"
    git clone --depth=1 --branch "$ML4W_INSTALLER_TAG" -c advice.detachedHead=false "$ML4W_INSTALLER_REPO" "$TEMP_DIR"
    (
        cd "$TEMP_DIR"
        make install
    )

    rm -rf "$TEMP_DIR"
    trap - EXIT INT TERM

    case ":$PATH:" in
        *":$HOME/.local/bin:"*) ;;
        *)
            export PATH="$HOME/.local/bin:$PATH"
            if [ -f "$HOME/.bashrc" ] && ! grep -q '\.local/bin' "$HOME/.bashrc"; then
                printf "\nexport PATH=\"\$HOME/.local/bin:\$PATH\"\n" >> "$HOME/.bashrc"
            fi
            ;;
    esac

    printf "%b\n" "${GREEN}ML4W Dotfiles Installer installed to ${HOME}/.local/bin.${RC}"
}

runProfile() {
    PROFILE_URL="$1"
    PROFILE_NAME="$2"
    if ! command_exists sudo; then
        printf "%b\n" "${RED}ml4w-dotfiles-installer requires sudo to install profile packages. Please install sudo and try again.${RC}"
        exit 1
    fi
    printf "%b\n" "${YELLOW}Launching ML4W Dotfiles Installer (${PROFILE_NAME})...${RC}"
    ml4w-dotfiles-installer --install "$PROFILE_URL"
}

main() {
    printf "%b\n" "${YELLOW}ML4W Dotfiles for Hyprland:${RC}"
    printf "%b\n" "${YELLOW}1.${RC} Install Stable Release (recommended)"
    printf "%b\n" "${YELLOW}2.${RC} Install Rolling Release"
    printf "%b\n" "${YELLOW}3.${RC} Install ML4W Dotfiles Installer only"
    printf "%b" "Enter your choice [1-3]: "

    CHOICE=''
    readMenuChoice CHOICE

    case "$CHOICE" in
        1)
            installBaseDeps
            installDotfilesInstaller
            runProfile "$ML4W_STABLE_PROFILE" "Stable"
            ;;
        2)
            installBaseDeps
            installDotfilesInstaller
            runProfile "$ML4W_ROLLING_PROFILE" "Rolling"
            ;;
        3)
            installBaseDeps
            installDotfilesInstaller
            ;;
        *)
            invalidChoice
            ;;
    esac
}

checkArch
checkEscalationTool
checkCommandRequirements "groups $ESCALATION_TOOL"
checkPackageManager 'nala apt-get dnf pacman zypper'
checkCurrentDirectoryWritable
checkSuperUser
checkDistro
main
