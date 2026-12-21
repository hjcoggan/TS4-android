#!/usr/bin/env bash
# Exercise the launcher without the game, SDK, display or existing saves.
set -euo pipefail
launcher=$(dirname "$0")/run-linux.sh
work=$(mktemp -d)
trap 'rm -f "$work/userdata/"{display,cvars}.conf "$work/check"; rmdir "$work"/{userdata,gamedata,updatedata,logs,cache} "$work"' EXIT
export TS4_GAME_DIR=$work TS4_BIN=$work/check TS4_SHARE=$work
mkdir "$work/userdata"
cat > "$TS4_BIN" <<'CHECK'
#!/usr/bin/env bash
set -eu
[[ $REX_VIDEO_MODE_WIDTH == 01920 && $REX_VIDEO_MODE_HEIGHT == 1080 ]]
[[ $REX_VIDEO_MODE_REFRESH_RATE == 60 && $REX_TEST_KEY == 'one=two' ]]
[[ $1 == 'a b' ]]
CHECK
chmod +x "$TS4_BIN"
export REX_VIDEO_MODE_REFRESH_RATE=60 REX_TEST_KEY=default
printf ' width = 01920\r\n aspect=16:09' > "$work/userdata/display.conf"
printf ' ; comment\n# comment\n test_key = one=two ' > "$work/userdata/cvars.conf"
bash "$launcher" 'a b'
for width in '1+2' '0x20' '99999999999999999' '0'; do
    printf 'width=%s\naspect=16:9\n' "$width" > "$work/userdata/display.conf"
    status=0
    bash "$launcher" 2>/dev/null || status=$?
    [[ $status == 2 ]]
done
for bad in 'height=abc' 'height=0' 'refresh=60hz' 'refresh=0'; do
    printf 'width=1280\n%s\n' "$bad" > "$work/userdata/display.conf"
    status=0
    bash "$launcher" 2>/dev/null || status=$?
    [[ $status == 2 ]]
done
