#!/usr/bin/env bash
set -euo pipefail
# Invoked only in the isolated CI X11/DBus session after installing the DEB.
export XDG_CONFIG_HOME="$(mktemp -d)"
export XDG_DATA_HOME="$(mktemp -d)"
/opt/paperplay/paperplay > /tmp/paperplay-start.log 2>&1 &
app_pid=$!
trap 'kill "$app_pid" 2>/dev/null || true; cat /tmp/paperplay-start.log' EXIT
sleep 5
kill -0 "$app_pid"
# A second launch must activate the original process and exit successfully.
timeout 5s /opt/paperplay/paperplay
kill -0 "$app_pid"
sleep 5
kill -0 "$app_pid"
