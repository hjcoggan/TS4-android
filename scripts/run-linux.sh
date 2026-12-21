#!/usr/bin/env bash
# Top Spin 4 on Linux: what TopSpin4Activity.java does on Android, before the game starts.
#
#   TS4_GAME_DIR   the game's folder (default ~/Games/ts4), holding
#                    gamedata/ updatedata/   from scripts/prepare-gamedata.sh
#                    cache/topspin4.shaderpack from scripts/build-shaders.sh
#                    userdata/               saves, settings, display.conf, cvars.conf
#   TS4_BIN        the game binary (default: topspin4 beside this script, or ../libexec/ts4)
#   TS4_SHARE      where pipeline-keys.txt is (default ../share/ts4); copied into the game folder
#
# userdata/display.conf  width=, height=, refresh=, aspect=W:H  -> REX_VIDEO_MODE_*
# userdata/cvars.conf    name=value per line                     -> REX_<NAME>
# userdata/input_script.txt  a scripted pad (src/script_input.h) -> REX_TS4_INPUT_SCRIPT
#
# Values already in the environment (for example from a launcher's manifest) are kept unless
# one of these files sets them.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
game_dir=${TS4_GAME_DIR:-${HOME}/Games/ts4}
bin=${TS4_BIN:-}
if [ -z "$bin" ]; then
    for candidate in "$here/topspin4" "$here/../libexec/ts4/topspin4"; do
        if [ -x "$candidate" ]; then bin=$candidate; break; fi
    done
fi
[ -n "$bin" ] || { echo "ts4: no topspin4 binary beside $here (set TS4_BIN)" >&2; exit 2; }

mkdir -p "$game_dir"/{gamedata,updatedata,userdata,cache,logs}

# The shipped pipeline key list is read from the executable folder, which is the game folder
# here (src/native/pipelines.cpp, LoadShippedKeys).
share=${TS4_SHARE:-$here/../share/ts4}
if [ -f "$share/pipeline-keys.txt" ] && ! cmp -s "$share/pipeline-keys.txt" "$game_dir/pipeline-keys.txt"; then
    cp -f "$share/pipeline-keys.txt" "$game_dir/pipeline-keys.txt"
fi
export REX_APP_FOLDER=$game_dir
export REX_EXECUTABLE_FOLDER=$game_dir

# Parse in this shell. Command substitutions used to fork three times per line.
trim() {
    local s=$2
    s=${s#"${s%%[![:space:]]*}"}
    printf -v "$1" '%s' "${s%"${s##*[![:space:]]}"}"
}

read_conf() {
    local line key value
    while IFS= read -r line || [ -n "$line" ]; do
        trim line "$line"
        case $line in ''|'#'*|';'*) continue ;; *=*) ;; *) continue ;; esac
        trim key "${line%%=*}"
        trim value "${line#*=}"
        "$2" "$key" "$value"
    done < "$1"
}

display_setting() {
    case ${1,,} in
        width) width=$2 ;;
        height) height=$2 ;;
        refresh) refresh=$2 ;;
        aspect) aspect=$2 ;;
    esac
}

cvar_setting() {
    [[ -n $1 ]] || return 0
    [[ $1 =~ ^[a-zA-Z0-9_]+$ ]] || { echo "ts4: invalid cvar name" >&2; return 2; }
    export "REX_${1^^}=$2"
}

display=$game_dir/userdata/display.conf
if [ -f "$display" ]; then
    width='' height='' refresh='' aspect=''
    read_conf "$display" display_setting
    if [[ -n $aspect && -n $width && -z $height ]]; then
        if [[ ! $width =~ ^[0-9]{1,9}$ || ! $aspect =~ ^([0-9]{1,9}):([0-9]{1,9})$ ]]; then
            echo "ts4: expected decimal width and aspect W:H" >&2
            exit 2
        fi
        num=${BASH_REMATCH[1]} den=${BASH_REMATCH[2]}
        if (( 10#$num == 0 || 10#$den == 0 )); then
            echo "ts4: aspect components must be positive" >&2
            exit 2
        fi
        height=$(( 10#$width * 10#$den / 10#$num ))
    fi
    for pair in "width:$width" "height:$height" "refresh:$refresh"; do
        k=${pair%%:*} v=${pair#*:}
        if [[ -n $v && ! $v =~ ^[0-9]{1,9}$ ]]; then
            echo "ts4: invalid display $k: expected positive integer" >&2
            exit 2
        fi
        if [[ -n $v ]] && (( 10#$v == 0 )); then
            echo "ts4: invalid display $k: must be positive" >&2
            exit 2
        fi
    done
    [ -n "$width" ] && export REX_VIDEO_MODE_WIDTH=$width
    [ -n "$height" ] && export REX_VIDEO_MODE_HEIGHT=$height
    [ -n "$refresh" ] && export REX_VIDEO_MODE_REFRESH_RATE=$refresh
fi

cvars=$game_dir/userdata/cvars.conf
if [ -f "$cvars" ]; then
    read_conf "$cvars" cvar_setting
fi

script=$game_dir/userdata/input_script.txt
[ -f "$script" ] && export REX_TS4_INPUT_SCRIPT=$script

cd "$game_dir"
exec "$bin" "$@"
