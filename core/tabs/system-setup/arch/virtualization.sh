#!/bin/sh -e

. ../../common-script.sh

checkKVM() {
    if [ ! -e "/dev/kvm" ]; then
        printf "%b\n" "${RED}KVM is not available. Make sure you have CPU virtualization support enabled in your BIOS/UEFI settings. Please refer https://wiki.archlinux.org/title/KVM for more information.${RC}"
    else
        "$ESCALATION_TOOL" usermod "$USER" -aG kvm
    fi
}

setupLibvirt() {
    printf "%b\n" "${YELLOW}Configuring Libvirt.${RC}"
    "$ESCALATION_TOOL" sed -i 's/^#\?firewall_backend\s*=\s*".*"/firewall_backend = "iptables"/' "/etc/libvirt/network.conf"

    if systemctl is-active --quiet polkit; then
        "$ESCALATION_TOOL" sed -i 's/^#\?auth_unix_ro\s*=\s*".*"/auth_unix_ro = "polkit"/' "/etc/libvirt/libvirtd.conf"
        "$ESCALATION_TOOL" sed -i 's/^#\?auth_unix_rw\s*=\s*".*"/auth_unix_rw = "polkit"/' "/etc/libvirt/libvirtd.conf"
    fi

    "$ESCALATION_TOOL" usermod "$USER" -aG libvirt

    for value in libvirt libvirt_guest; do
        if ! grep -wq "$value" /etc/nsswitch.conf; then
            "$ESCALATION_TOOL" sed -i "/^hosts:/ s/$/ ${value}/" /etc/nsswitch.conf
        fi
    done

    "$ESCALATION_TOOL" systemctl enable --now libvirtd.service
    "$ESCALATION_TOOL" virsh net-autostart default

    checkKVM
}

main() {
    printf "%b\n" "${YELLOW}Choose what to install:${RC}"
    printf "%b\n" "1. ${YELLOW}QEMU${RC}"
    printf "%b\n" "2. ${YELLOW}QEMU-Emulators ( Extended architectures )${RC}"
    printf "%b\n" "3. ${YELLOW}Libvirt${RC}"
    printf "%b\n" "4. ${YELLOW}Virt-Manager${RC}"
    printf "%b\n" "5. ${YELLOW}All${RC}"
    printf "%b" "Enter your choice [1-5]: "
    CHOICE=''
    readMenuChoice CHOICE
    case "$CHOICE" in
        1) set -- qemu-desktop ;;
        2) set -- qemu-emulators-full swtpm ;;
        3) set -- libvirt dmidecode dnsmasq iptables-nft ;;
        4) set -- virt-manager ;;
        5) set -- qemu-desktop qemu-emulators-full swtpm \
                  libvirt dmidecode dnsmasq iptables-nft virt-manager ;;
        *) printf "%b\n" "${RED}Invalid choice.${RC}" && exit 1 ;;
    esac

    # Resolve the whole selection before changing groups, networking or services.
    "$ESCALATION_TOOL" "$PACKAGER" -S --needed --noconfirm "$@" || {
        status=$?
        printf "%b\n" "${RED}Package installation failed. Skipping configuration.${RC}" >&2
        if [ "$DTYPE" = omarchy ]; then
            printf "%s\n" "For dependency conflicts, run 'omarchy update' and retry." >&2
        else
            printf "%s\n" "For dependency conflicts, run a full system upgrade and retry." >&2
        fi
        return "$status"
    }

    case "$CHOICE" in
        1) checkKVM ;;
        3|5) setupLibvirt ;;
    esac
}

checkEnv --no-aur
if [ "$PACKAGER" != pacman ]; then
    printf "%b\n" "${RED}This installer requires pacman.${RC}" >&2
    exit 1
fi
main
