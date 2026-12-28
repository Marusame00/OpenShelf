#!/bin/bash
# OpenShelf Blood launcher for macOS.
# Double-click this file in Finder. Keep the Terminal window open while you
# use OpenShelf; closing the window (or pressing Ctrl-C) stops the server.
set -u

DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$DIR" || exit 1

BIN="$DIR/openshelf"
PORT="${OSHELF_PORT:-8095}"
URL="http://localhost:${PORT}/"
LOG="${TMPDIR:-/tmp}/openshelf-blood-server.log"
PID=""

pause() {
  if [ -t 0 ]; then
    printf '\nPress Return to close this window... '
    read -r _ || true
  fi
}

cleanup() {
  if [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; then
    kill "$PID" 2>/dev/null || true
    wait "$PID" 2>/dev/null || true
  fi
}

trap cleanup EXIT
trap 'cleanup; exit 130' INT
trap 'cleanup; exit 143' TERM
trap 'cleanup; exit 129' HUP

if [ ! -x "$BIN" ]; then
  echo "OpenShelf Blood could not start: the program 'openshelf' is missing."
  echo "Expected it next to this file in:"
  echo "  $DIR"
  echo "Extract the whole archive again and keep all files in the same folder."
  pause
  exit 1
fi

if [ ! -f "$DIR/public/index.html" ]; then
  echo "OpenShelf Blood could not start: the 'public' folder is missing."
  echo "Expected it next to this file in:"
  echo "  $DIR"
  echo "Extract the whole archive again and keep all files in the same folder."
  pause
  exit 1
fi

echo "Starting OpenShelf Blood..."
"$BIN" --port "$PORT" > "$LOG" 2>&1 &
PID=$!

READY=0
i=0
while [ "$i" -lt 150 ]; do
  if ! kill -0 "$PID" 2>/dev/null; then
    break
  fi
  if curl -fsS -o /dev/null "$URL" 2>/dev/null; then
    READY=1
    break
  fi
  sleep 0.1
  i=$((i + 1))
done

if [ "$READY" -ne 1 ]; then
  echo
  echo "OpenShelf Blood failed to start on port ${PORT}."
  if [ -s "$LOG" ]; then
    echo "--- server output ---"
    cat "$LOG"
    echo "--------------------"
  fi
  echo "If another program is using port ${PORT}, close it or start on another port:"
  echo "  OSHELF_PORT=8096 \"$0\""
  cleanup
  PID=""
  pause
  exit 1
fi

echo
echo "OpenShelf Blood is running at ${URL}"
echo "Your web browser should open automatically."
echo "Keep this window open while you use OpenShelf."
echo "Close this window or press Ctrl-C to stop the server."
echo

open "$URL" 2>/dev/null || echo "Open ${URL} in your browser."

# Wait for the server; if it exits on its own, show why.
wait "$PID"
STATUS=$?
PID=""
if [ "$STATUS" -ne 0 ]; then
  echo
  echo "OpenShelf Blood stopped unexpectedly (exit code ${STATUS})."
  if [ -s "$LOG" ]; then
    echo "--- server output ---"
    cat "$LOG"
    echo "--------------------"
  fi
  pause
fi
exit "$STATUS"
