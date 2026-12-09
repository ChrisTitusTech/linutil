#!/bin/sh -e

. ../../common-script.sh

DNF_CONF="/etc/dnf/dnf.conf"

set_dnf_option() {
    key="$1"
    value="$2"

    if [ -e "$DNF_CONF" ] && [ ! -f "$DNF_CONF" ]; then
        printf "%s\n" "Refusing to replace non-regular file: $DNF_CONF" >&2
        return 1
    fi

    tmp_file=$(mktemp)
    src_file=""
    status=0

    if [ -r "$DNF_CONF" ]; then
        input_file="$DNF_CONF"
    elif [ -x "$(dirname "$DNF_CONF")" ] && [ ! -e "$DNF_CONF" ]; then
        input_file="/dev/null"
    else
        src_file=$(mktemp)
        "$ESCALATION_TOOL" cat "$DNF_CONF" > "$src_file" || status=$?
        input_file="$src_file"
    fi

    if [ "$status" -eq 0 ]; then
        awk -v key="$key" -v val="$value" '
            function section_name(line, s) {
                s = line
                sub(/[#;].*/, "", s)
                sub(/^[[:space:]]+/, "", s)
                sub(/[[:space:]]+$/, "", s)
                if (s ~ /^\[[^][]+\]$/) {
                    return substr(s, 2, length(s) - 2)
                }
                return ""
            }
            BEGIN {
                active_re = "^[[:space:]]*" key "[[:space:]]*="
                commented_re = "^[[:space:]]*[#;][[:space:]]*" key "[[:space:]]*="
                n = 0
                in_main = 0
                has_main = 0
                first_active = 0
                first_commented = 0
                last_main_nonblank = 0
            }
            {
                n++
                lines[n] = $0
                sec = section_name($0)
                if (sec != "") {
                    if (sec == "main") {
                        in_main = 1
                        has_main = 1
                        last_main_nonblank = n
                    } else {
                        in_main = 0
                    }
                    next
                }
                if (in_main) {
                    if ($0 !~ /^[[:space:]]*$/) {
                        last_main_nonblank = n
                    }
                    if ($0 ~ active_re) {
                        is_active[n] = 1
                        if (!first_active) {
                            first_active = n
                        }
                    } else if ($0 ~ commented_re) {
                        if (!first_commented) {
                            first_commented = n
                        }
                    }
                }
            }
            END {
                if (!has_main) {
                    for (i = 1; i <= n; i++) {
                        print lines[i]
                    }
                    if (n > 0 && lines[n] !~ /^[[:space:]]*$/) {
                        print ""
                    }
                    print "[main]"
                    print key "=" val
                    exit 0
                }

                target = first_active ? first_active : first_commented
                insert_after = target ? 0 : last_main_nonblank

                for (i = 1; i <= n; i++) {
                    if (i == target) {
                        print key "=" val
                    } else if (i in is_active) {
                        continue
                    } else {
                        print lines[i]
                    }
                    if (i == insert_after) {
                        print key "=" val
                    }
                }
            }
        ' "$input_file" > "$tmp_file" || status=$?
    fi

    if [ "$status" -eq 0 ]; then
        # shellcheck disable=SC2016
        "$ESCALATION_TOOL" sh -c '
            dest=$1
            if [ -L "$dest" ] && command -v readlink >/dev/null 2>&1; then
                dest=$(readlink -f "$dest") || exit 1
            fi
            if [ -e "$dest" ] && [ ! -f "$dest" ]; then
                printf "%s\n" "Refusing to replace non-regular file: $dest" >&2
                exit 1
            fi
            dir=$(dirname "$dest")
            staged=$(mktemp "${dir}/.dnf.conf.XXXXXX") || exit 1
            if [ -e "$dest" ]; then
                if ! cp -p "$dest" "$staged"; then
                    rm -f "$staged"
                    exit 1
                fi
                if command -v chcon >/dev/null 2>&1; then
                    chcon --reference="$dest" "$staged" 2>/dev/null || true
                fi
            elif ! chmod 0644 "$staged"; then
                rm -f "$staged"
                exit 1
            fi
            if ! cat > "$staged" || ! mv -f "$staged" "$dest"; then
                rm -f "$staged"
                exit 1
            fi
        ' _ "$DNF_CONF" < "$tmp_file" || status=$?
    fi

    rm -f "$tmp_file"
    if [ -n "$src_file" ]; then
        rm -f "$src_file"
    fi
    return "$status"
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
