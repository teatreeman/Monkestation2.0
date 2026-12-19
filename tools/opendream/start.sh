#!/usr/bin/env bash
# Runs Bastion on OpenDream, and starts the server again after each round.
# The setup guide is .github/guides/OPENDREAM.md.
#
# By default, these are next to the Bastion folder. Set the variables to use other paths:
#   SERVER_DIR  the packaged OpenDream server   (default: ../server/OpenDreamServer_linux-x64)
#   CONFIG      the server config               (default: ../server_config.toml)
#   DATA_DIR    OpenDream's own data            (default: ../server_data)
#
# Extra arguments go to the server. Press Ctrl+C to stop.
set -u

GAME="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BASE="$(dirname "$GAME")"
SERVER_DIR="$(realpath -m "${SERVER_DIR:-$BASE/server/OpenDreamServer_linux-x64}")"
CONFIG="$(realpath -m "${CONFIG:-$BASE/server_config.toml}")"
DATA_DIR="$(realpath -m "${DATA_DIR:-$BASE/server_data}")"

for file in "$SERVER_DIR/Robust.Server.dll" "$CONFIG" "$GAME/tgstation.json" "$GAME/librust_g64.so" "$GAME/tgui/public/tgui.bundle.js"; do
	if [ ! -f "$file" ]; then
		echo "start.sh: $file is missing. See .github/guides/OPENDREAM.md." >&2
		exit 1
	fi
done

cd "$GAME" || exit 1
mkdir -p "$DATA_DIR"

server_pid=""
stopping=0
stop() {
	stopping=1
	[ -n "$server_pid" ] && kill -TERM "$server_pid" 2>/dev/null
}
trap stop INT TERM

while [ "$stopping" -eq 0 ]; do
	dotnet "$SERVER_DIR/Robust.Server.dll" \
		--config-file "$CONFIG" \
		--data-dir "$DATA_DIR" \
		--cvar "opendream.json_path=$GAME/tgstation.json" \
		"$@" &
	server_pid=$!

	# A signal ends "wait" early, so wait until the server is really gone.
	wait "$server_pid"
	status=$?
	while kill -0 "$server_pid" 2>/dev/null; do
		wait "$server_pid"
		status=$?
	done

	[ "$stopping" -eq 1 ] && break

	# The round ended: world.Reboot() makes the server exit with status 0.
	# Any other status is a crash. Stop, so that a broken setup does not restart forever.
	if [ "$status" -ne 0 ]; then
		echo "start.sh: the server stopped with status $status." >&2
		exit "$status"
	fi
	echo "start.sh: the round ended. Starting the server again."
	sleep 2
done
echo "start.sh: stopped."
