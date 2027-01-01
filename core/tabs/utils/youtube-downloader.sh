#!/bin/sh -e

. ../common-script.sh

TAB=$(printf '\t')

install_dependencies() {
    missing=""
    for cmd in yt-dlp ffmpeg fzf; do
        if ! command_exists "$cmd"; then
            missing="${missing:+$missing }$cmd"
        fi
    done

    if [ -z "$missing" ]; then
        return 0
    fi

    printf "%b\n" "${YELLOW}Missing dependencies: ${missing}. Installing...${RC}"
    checkEnv --no-aur

    package_list="$missing"
    if [ "$PACKAGER" = "dnf" ]; then
        package_list=""
        # shellcheck disable=SC2086
        for pkg in $missing; do
            if [ "$pkg" = "ffmpeg" ]; then
                pkg="ffmpeg-free"
            fi
            package_list="${package_list:+$package_list }$pkg"
        done
    fi

    # Package names are plain tokens separated by spaces in $package_list.
    IFS=' '
    # shellcheck disable=SC2086
    set -- $package_list
    unset IFS

    case "$PACKAGER" in
        pacman)
            if ! "$ESCALATION_TOOL" "$PACKAGER" -S --noconfirm --needed "$@"; then
                printf "%b\n" "${RED}Failed to install dependencies: ${missing}${RC}" >&2
                exit 1
            fi
            ;;
        apk)
            if ! "$ESCALATION_TOOL" "$PACKAGER" add "$@"; then
                printf "%b\n" "${RED}Failed to install dependencies: ${missing}${RC}" >&2
                exit 1
            fi
            ;;
        xbps-install)
            if ! "$ESCALATION_TOOL" "$PACKAGER" -Sy "$@"; then
                printf "%b\n" "${RED}Failed to install dependencies: ${missing}${RC}" >&2
                exit 1
            fi
            ;;
        apt-get|nala|dnf|zypper|eopkg)
            if ! "$ESCALATION_TOOL" "$PACKAGER" install -y "$@"; then
                printf "%b\n" "${RED}Failed to install dependencies: ${missing}${RC}" >&2
                exit 1
            fi
            ;;
        *)
            printf "%b\n" "${RED}Unsupported package manager: ${PACKAGER}${RC}" >&2
            printf "%b\n" "${RED}Install these manually first: ${missing}${RC}" >&2
            exit 1
            ;;
    esac

    for cmd in yt-dlp ffmpeg fzf; do
        if ! command_exists "$cmd"; then
            printf "%b\n" "${RED}Required command is still missing: ${cmd}${RC}" >&2
            exit 1
        fi
    done
}

is_direct_url() {
    case "$1" in
        http://*|https://*)
            return 0
            ;;
        youtube.com/*|www.youtube.com/*|m.youtube.com/*|music.youtube.com/*|youtu.be/*)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

is_playlist_url() {
    case "$1" in
        *"?"list=*|*"&"list=*)
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

search_youtube() {
    search_query="$1"
    yt-dlp "ytsearch6:${search_query}" \
        --flat-playlist \
        --print "%(id)s${TAB}%(title)s${TAB}%(channel)s${TAB}%(duration_string)s" \
        --playlist-end 6 \
        --skip-download \
        --quiet
}

select_search_result() {
    printf "%b\n" "Searching for: ${query}..." >&2
    if ! results=$(search_youtube "$query"); then
        printf "%b\n" "${RED}Search failed.${RC}" >&2
        return 1
    fi
    if [ -z "$results" ]; then
        printf "%b\n" "${RED}No results found.${RC}" >&2
        return 1
    fi

    if ! selected=$(printf '%s\n' "$results" | fzf \
        --delimiter "$TAB" \
        --with-nth 2 \
        --preview 'printf "URL: https://youtube.com/watch?v=%s\nTitle: %s\nChannel: %s\nDuration: %s\n" {1} {2} {3} {4}' \
        --preview-window 'bottom' \
        --height 80% \
        --layout reverse \
        --header 'Select video to download (Ctrl-C to cancel)'); then
        return 1
    fi

    if [ -z "$selected" ]; then
        return 1
    fi

    printf '%s\n' "$selected"
}

choose_media_type() {
    if ! printf '%s\n' "Audio (mp3)" "Video (mp4)" | fzf \
        --height 40% \
        --layout reverse \
        --prompt 'Format> ' \
        --header 'Download as (Ctrl-C to cancel)'; then
        return 1
    fi
}

choose_download_dir() {
    if command_exists fd; then
        dirs=$(fd --type d --absolute-path . "$HOME" 2>/dev/null || true)
    else
        dirs=$(find "$HOME" -mindepth 1 -type d -not -path '*/.*' 2>/dev/null || true)
    fi
    if [ -z "$dirs" ]; then
        dirs="$HOME"
    fi

    fzf_status=0
    selected=$(printf '%s\n' "$dirs" | fzf \
        --height 80% \
        --layout reverse \
        --print-query \
        --prompt 'Folder> ' \
        --header 'Select a folder or type a path (Ctrl-C to cancel)' \
        --preview 'ls -la -- {}' \
        --preview-window 'right:50%') || fzf_status=$?

    typed=$(printf '%s\n' "$selected" | sed -n '1p')
    choice=$(printf '%s\n' "$selected" | sed -n '2p')

    if [ "$fzf_status" -eq 1 ] && [ -n "$typed" ]; then
        printf '%s\n' "$typed"
    elif [ "$fzf_status" -ne 0 ]; then
        return 1
    elif [ -n "$choice" ]; then
        printf '%s\n' "$choice"
    elif [ -n "$typed" ]; then
        printf '%s\n' "$typed"
    else
        return 1
    fi
}

resolve_download_dir() {
    dir="$1"
    case "$dir" in
        "~"*)
            dir="$HOME${dir#\~}"
            ;;
    esac
    case "$dir" in
        /*)
            ;;
        *)
            dir="$HOME/$dir"
            ;;
    esac
    if ! mkdir -p "$dir"; then
        return 1
    fi
    printf '%s\n' "$dir"
}

download_audio() {
    url="$1"
    dir="${2%/}"
    output="$3"
    printf "%b\n" "Downloading audio to: ${dir}"
    if ! yt-dlp -x \
        --audio-format mp3 \
        --audio-quality 0 \
        --convert-thumbnails jpg \
        --ppa "ThumbnailsConvertor+ffmpeg_o:-vf crop='ih:ih'" \
        --embed-thumbnail \
        --embed-metadata \
        --sponsorblock-remove all \
        --parse-metadata "%(title)s:%(title)s" \
        --parse-metadata "%(artist)s:%(artist)s" \
        --output "$output" \
        "$url"; then
        printf "%b\n" "${RED}Audio download failed.${RC}" >&2
        exit 1
    fi
    printf "%b\n" "${GREEN}Audio download complete.${RC}"
}

download_video() {
    url="$1"
    dir="${2%/}"
    output="$3"
    printf "%b\n" "Downloading video to: ${dir}"
    if ! yt-dlp -f "bv*[ext=mp4]+ba[ext=m4a]/b[ext=mp4]/bv*+ba/b" \
        --merge-output-format mp4 \
        --remux-video mp4 \
        --convert-thumbnails jpg \
        --embed-thumbnail \
        --embed-metadata \
        --sponsorblock-remove all \
        --output "$output" \
        "$url"; then
        printf "%b\n" "${RED}Video download failed.${RC}" >&2
        exit 1
    fi
    printf "%b\n" "${GREEN}Video download complete.${RC}"
}

main() {
    query="${1:-}"
    if [ -z "$query" ]; then
        printf 'Search or URL> '
        if ! read -r query; then
            printf '\n'
            exit 1
        fi
        if [ -z "$query" ]; then
            printf "%b\n" "${RED}A search query or URL is required.${RC}" >&2
            exit 1
        fi
    fi

    if is_direct_url "$query"; then
        video_url="$query"
        case "$video_url" in
            http://*|https://*)
                ;;
            *)
                video_url="https://${video_url}"
                ;;
        esac
    else
        if ! selected=$(select_search_result); then
            printf "%b\n" "Not selected, exiting..." >&2
            exit 1
        fi
        video_id=$(printf '%s\n' "$selected" | cut -f1)
        video_url="https://youtube.com/watch?v=${video_id}"
    fi

    if ! media_type=$(choose_media_type); then
        printf "%b\n" "Not selected, exiting..." >&2
        exit 1
    fi
    if [ -z "$media_type" ]; then
        printf "%b\n" "Not selected, exiting..." >&2
        exit 1
    fi

    case "$media_type" in
        Audio*)
            default_dir="$HOME/Music"
            ;;
        Video*)
            default_dir="$HOME/Videos"
            ;;
        *)
            printf "%b\n" "${RED}Unknown media type: ${media_type}${RC}" >&2
            exit 1
            ;;
    esac

    if ! destination=$(printf '%s\n' "Default (${default_dir})" "Choose a folder..." | fzf \
        --height 40% \
        --layout reverse \
        --prompt 'Destination> ' \
        --header 'Where to save (Ctrl-C to cancel)'); then
        printf "%b\n" "Not selected, exiting..." >&2
        exit 1
    fi

    case "$destination" in
        Default*)
            download_dir="$default_dir"
            ;;
        Choose*)
            if ! download_dir=$(choose_download_dir); then
                printf "%b\n" "Not selected, exiting..." >&2
                exit 1
            fi
            ;;
        *)
            printf "%b\n" "Not selected, exiting..." >&2
            exit 1
            ;;
    esac

    if ! resolved_dir=$(resolve_download_dir "$download_dir"); then
        printf "%b\n" "${RED}Could not create download directory: ${download_dir}${RC}" >&2
        exit 1
    fi
    download_dir="$resolved_dir"

    escaped_dir=$(printf '%s' "$download_dir" | sed 's/%/%%/g')
    if is_playlist_url "$video_url"; then
        output_dir="${escaped_dir}/%(playlist_title)s/videos"
        playlist_download=true
    else
        output_dir="$escaped_dir"
        playlist_download=false
    fi

    printf 'Output filename without extension (leave empty for video title): '
    if ! read -r filename; then
        printf '\n'
        exit 1
    fi
    case "$filename" in
        *.mp3|*.mp4|*.m4a|*.webm|*.mkv|*.opus|*.wav|*.flac|*.ogg)
            filename="${filename%.*}"
            ;;
    esac
    if [ -z "$filename" ]; then
        output_template="${output_dir}/%(title)s.%(ext)s"
    else
        escaped_name=$(printf '%s' "$filename" | sed 's/%/%%/g')
        if [ "$playlist_download" = true ]; then
            output_template="${output_dir}/${escaped_name} - %(playlist_index)s - %(title)s.%(ext)s"
        else
            output_template="${output_dir}/%(playlist_index&{} - |)s${escaped_name}.%(ext)s"
        fi
    fi

    case "$media_type" in
        Audio*)
            download_audio "$video_url" "$download_dir" "$output_template"
            ;;
        Video*)
            download_video "$video_url" "$download_dir" "$output_template"
            ;;
    esac
}

install_dependencies
main "$@"
