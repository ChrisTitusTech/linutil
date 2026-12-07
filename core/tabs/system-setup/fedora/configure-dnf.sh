#!/bin/sh -e

. ../../common-script.sh

set_dnf_option() {
    key="$1"
    value="$2"
    if grep -Eq "^[[:space:]]*${key}[[:space:]]*=" /etc/dnf/dnf.conf 2>/dev/null; then
        "$ESCALATION_TOOL" sed -i "s/^[[:space:]]*${key}[[:space:]]*=.*/${key}=${value}/" /etc/dnf/dnf.conf
    else
        printf '%s=%s\n' "$key" "$value" | "$ESCALATION_TOOL" tee -a /etc/dnf/dnf.conf >/dev/null
    fi
}

configureDNF() {
    case "$PACKAGER" in
        dnf)
            printf "%b\n" "${YELLOW}Configuring DNF...${RC}"
            set_dnf_option max_parallel_downloads 10
            set_dnf_option fastestmirror True
            set_dnf_option defaultyes True
            "$ESCALATION_TOOL" "$PACKAGER" -y install dnf-plugins-core
            ;;
        *)
            printf "%b\n" "${RED}Unsupported distribution: $DTYPE${RC}"
            ;;
    esac
}

checkEnv
checkEscalationTool
configureDNF
