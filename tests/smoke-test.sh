#!/bin/bash
# Smoke test for the image: start it like Unraid would, open the console as
# root (like Unraid's "Console" button) and check that everything runs as the
# MEGA user. Usage: tests/smoke-test.sh <image>
set -euo pipefail

IMAGE="${1:?usage: $0 <image>}"
NAME="megacmd-smoke-$$"
WORK="$(mktemp -d)"
mkdir -p "$WORK/config" "$WORK/downloads"
chmod 777 "$WORK/downloads"

cleanup() { docker rm -f "$NAME" >/dev/null 2>&1 || true; }
trap cleanup EXIT

fail() { echo "FAIL: $*"; docker logs "$NAME" 2>&1 | tail -30; exit 1; }

docker run -d --name "$NAME" \
    -e PUID=1234 -e PGID=1234 -e UMASK=000 -e TZ=Europe/Berlin \
    -v "$WORK/config:/config" -v "$WORK/downloads:/downloads" \
    "$IMAGE" >/dev/null

echo "Waiting for MEGAcmd server..."
for _ in $(seq 1 30); do
    docker exec "$NAME" pgrep -x mega-cmd-server >/dev/null 2>&1 && break
    sleep 1
done
docker exec "$NAME" pgrep -x mega-cmd-server >/dev/null || fail "server not running"

server_uid=$(docker exec "$NAME" sh -c 'stat -c %u /proc/$(pgrep -x mega-cmd-server)')
[ "$server_uid" = "1234" ] || fail "server runs as uid $server_uid, expected 1234"
echo "ok: server runs as uid 1234"

# The idle server must not burn CPU (regression: spinning wait_until on musl).
cpu_ticks() { docker exec "$NAME" sh -c 'awk "{print \$14+\$15}" /proc/$(pgrep -x mega-cmd-server)/stat'; }
sleep 5
t0=$(cpu_ticks); sleep 10; t1=$(cpu_ticks)
used=$(( t1 - t0 ))   # clock ticks (1/100 s) over 10 s
[ "$used" -lt 100 ] || fail "idle server used ${used} ticks of CPU in 10 s (expected < 100, i.e. < 10% of one core)"
echo "ok: idle server is quiet (${used} ticks in 10 s)"

# Interactive root console, as opened by Unraid (needs a TTY, hence `script`).
out=$(printf '%s\n' \
    'echo "UID=$(id -u) GID=$(id -g) PWD=$(pwd)"' \
    'touch smoke-file' \
    'mega-version' \
    'mega-permissions' \
    'screen -dmS smoke sleep 60' \
    'screen -ls' \
    'exit' \
    | script -qec "docker exec -it $NAME bash" /dev/null 2>&1 | tr -d '\r')
echo "$out"

grep -q 'UID=1234 GID=1234 PWD=/downloads' <<<"$out" || fail "console did not switch to the MEGA user in /downloads"
echo "ok: console runs as MEGA user in /downloads"

grep -qi 'MEGAcmd version' <<<"$out" || fail "mega-version did not answer"
echo "ok: mega-* commands reach the server"

# MEGAcmd must follow UMASK=000 for downloads, not its built-in 600/700.
grep -q 'Default files permissions: 666' <<<"$out" || fail "MEGAcmd default file permissions are not 666 (UMASK=000)"
grep -q 'Default folders permissions: 777' <<<"$out" || fail "MEGAcmd default folder permissions are not 777 (UMASK=000)"
echo "ok: MEGAcmd creates downloads as 666/777"

grep -q 'smoke' <<<"$out" || fail "screen session not listed"
echo "ok: screen works for the MEGA user"

owner=$(stat -c '%u:%g' "$WORK/downloads/smoke-file")
[ "$owner" = "1234:1234" ] || fail "new file owned by $owner, expected 1234:1234"
mode=$(stat -c '%a' "$WORK/downloads/smoke-file")
[ "$mode" = "666" ] || fail "new file has mode $mode, expected 666 (UMASK=000)"
echo "ok: files belong to 1234:1234 with mode 666"

[ -d "$WORK/config/.megaCmd" ] || fail "no .megaCmd in /config"
echo "ok: state lives in /config"

# The licenses must ship with the binaries.
for f in MEGAcmd-LICENSE MEGA-SDK-LICENSE GPL-3.0.txt SOURCE; do
    docker exec "$NAME" test -s "/usr/share/licenses/megacmd/$f" || fail "license file $f missing"
done
echo "ok: license files are in the image"

# Escape hatch: a root shell on request.
root_out=$(printf '%s\n' 'echo "ROOT_UID=$(id -u)"' 'exit' \
    | script -qec "docker exec -it -e MEGA_STAY_ROOT=1 $NAME bash" /dev/null 2>&1 | tr -d '\r')
grep -q 'ROOT_UID=0' <<<"$root_out" || fail "MEGA_STAY_ROOT=1 did not keep a root shell"
echo "ok: MEGA_STAY_ROOT=1 keeps root"

echo "All smoke tests passed."
