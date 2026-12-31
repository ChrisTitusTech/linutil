#!/bin/sh -e

. ../common-script.sh

uninstallWitty() {
    if ! command_exists witty; then
        printf "%b\n" "${GREEN}Witty is not installed.${RC}"
        return 0
    fi

    printf "%b\n" "${YELLOW}Uninstalling Witty...${RC}"
    if [ "$PACKAGER" = "pacman" ]; then
        removed=0
        for pkg in witty-bin witty; do
            if pacman -Qi "$pkg" >/dev/null 2>&1; then
                "$ESCALATION_TOOL" pacman -Rns --noconfirm "$pkg"
                removed=1
            fi
        done
        if [ "$removed" -eq 1 ]; then
            printf "%b\n" "${GREEN}Witty has been uninstalled.${RC}"
            return 0
        fi
    fi

    if [ ! -e /usr/local/bin/witty ] && [ ! -e /usr/local/lib/libwitty-vt.so ] && [ ! -d /usr/local/share/witty ] && [ ! -d /usr/local/include/witty ]; then
        printf "%b\n" "${RED}Witty is installed outside /usr/local and was not managed by pacman. Please remove it with the method used to install it.${RC}"
        exit 1
    fi

    "$ESCALATION_TOOL" rm -f \
        /usr/local/bin/wittyclient \
        /usr/local/lib/libwitty-vt.so \
        /usr/local/lib/libwitty-vt.so.0 \
        /usr/local/lib/libwitty-vt.so.* \
        /usr/local/share/applications/com.witty_terminal.witty.desktop \
        /usr/local/share/bash-completion/completions/witty.bash \
        /usr/local/share/bat/syntaxes/witty.sublime-syntax \
        /usr/local/share/fish/vendor_completions.d/witty.fish \
        /usr/local/share/kio/servicemenus/com.witty_terminal.witty.desktop \
        /usr/local/share/metainfo/com.witty_terminal.witty.metainfo.xml \
        /usr/local/share/nautilus-python/extensions/witty.py \
        /usr/local/share/nvim/site/compiler/witty.vim \
        /usr/local/share/nvim/site/ftdetect/witty.vim \
        /usr/local/share/nvim/site/ftplugin/witty.vim \
        /usr/local/share/nvim/site/syntax/witty.vim \
        /usr/local/share/pkgconfig/libwitty-vt.pc \
        /usr/local/share/terminfo/w/witty \
        /usr/local/share/terminfo/x/xterm-witty \
        /usr/local/share/vim/vimfiles/compiler/witty.vim \
        /usr/local/share/vim/vimfiles/ftdetect/witty.vim \
        /usr/local/share/vim/vimfiles/ftplugin/witty.vim \
        /usr/local/share/vim/vimfiles/syntax/witty.vim \
        /usr/local/share/zsh/site-functions/_witty

    "$ESCALATION_TOOL" rm -rf \
        /usr/local/include/witty \
        /usr/local/share/witty

    for icon in /usr/local/share/icons/hicolor/*/apps/com.witty_terminal.witty.*; do
        [ -e "$icon" ] || continue
        "$ESCALATION_TOOL" rm -f "$icon"
    done

    for mo in /usr/local/share/locale/*/LC_MESSAGES/com.witty_terminal.witty.mo; do
        [ -e "$mo" ] || continue
        "$ESCALATION_TOOL" rm -f "$mo"
    done

    "$ESCALATION_TOOL" rm -f /usr/local/bin/witty

    if command_exists ldconfig; then
        "$ESCALATION_TOOL" ldconfig
    fi

    if command_exists update-desktop-database && [ -d /usr/local/share/applications ]; then
        "$ESCALATION_TOOL" update-desktop-database -q /usr/local/share/applications || true
    fi

    if command_exists gtk-update-icon-cache && [ -f /usr/local/share/icons/hicolor/index.theme ]; then
        "$ESCALATION_TOOL" gtk-update-icon-cache -q -f /usr/local/share/icons/hicolor || true
    fi

    printf "%b\n" "${GREEN}Witty has been uninstalled. User configuration in ~/.config/witty was preserved.${RC}"
}

checkEnv --no-aur
uninstallWitty
