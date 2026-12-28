#!/usr/bin/env bash
# Smoke test for the OpenShelf Blood server (Linux and macOS).
# usage: smoke.sh <openshelf-binary> <run-dir-containing-public>
# Runs the real binary against a temp data dir and media folder and checks
# the HTTP, streaming, thumbnail and UPnP surfaces end to end.
set -euo pipefail

OS=$(uname -s)
BIN="$(cd "$(dirname "$1")" && pwd -P)/$(basename "$1")"
RUN_DIR="$(cd "$2" && pwd -P)"
PORT=${SMOKE_PORT:-18095}
BASE="http://127.0.0.1:$PORT"

WORK=$(mktemp -d)
DATA="$WORK/data"
MEDIA="$WORK/media"
EXTRA="$WORK/extra"
PID=""

cleanup() {
  if [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; then
    kill "$PID" 2>/dev/null || true
    wait "$PID" 2>/dev/null || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

fail() {
  echo "FAIL: $*" >&2
  echo "--- server log ---" >&2
  cat "$WORK/server.log" >&2 || true
  exit 1
}

pass() { echo "ok: $*"; }

urlenc() {
  python3 -c 'import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$1"
}

start_server() {
  if [ "$OS" = "Darwin" ]; then
    # Only system tools on PATH: proves thumbnails use the built-in sips and
    # do not depend on ImageMagick being installed.
    ( cd "$RUN_DIR" && PATH="/usr/bin:/bin:/usr/sbin:/sbin" exec "$BIN" --root "$MEDIA" --port "$PORT" --data-dir "$DATA" ) > "$WORK/server.log" 2>&1 &
  else
    ( cd "$RUN_DIR" && exec "$BIN" --root "$MEDIA" --port "$PORT" --data-dir "$DATA" ) > "$WORK/server.log" 2>&1 &
  fi
  PID=$!
  local i=0
  while [ "$i" -lt 150 ]; do
    if curl -fsS -o /dev/null "$BASE/" 2>/dev/null; then return 0; fi
    if ! kill -0 "$PID" 2>/dev/null; then fail "server exited during startup"; fi
    sleep 0.1
    i=$((i + 1))
  done
  fail "server did not answer on $BASE within 15s"
}

stop_server() {
  kill "$PID" 2>/dev/null || true
  wait "$PID" 2>/dev/null || true
  PID=""
}

command -v python3 >/dev/null || fail "python3 not found"
if [ "$OS" != "Darwin" ]; then
  command -v convert >/dev/null || fail "ImageMagick convert not found"
  command -v identify >/dev/null || fail "ImageMagick identify not found"
fi

mkdir -p "$MEDIA/Movies" "$EXTRA"
head -c 1048576 /dev/urandom > "$MEDIA/Movies/clip.mp4"
: > "$MEDIA/Movies/empty.mp4"
if [ "$OS" = "Darwin" ]; then
  # Build the fixture with python3 (PNG) + sips (JPEG): no ImageMagick needed.
  python3 - "$WORK/poster.png" 800 600 <<'PY'
import struct, sys, zlib
path, w, h = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
rows = b"".join(b"\x00" + bytes([200, 40, 40]) * w for _ in range(h))
def chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xffffffff)
png = (b"\x89PNG\r\n\x1a\n"
       + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
       + chunk(b"IDAT", zlib.compress(rows))
       + chunk(b"IEND", b""))
open(path, "wb").write(png)
PY
  sips -s format jpeg -z 600 800 "$WORK/poster.png" --out "$MEDIA/Movies/poster.jpg" >/dev/null
  sips -s format jpeg -z 80 100 "$WORK/poster.png" --out "$MEDIA/Movies/small.jpg" >/dev/null
else
  convert -size 800x600 gradient:red-blue "$MEDIA/Movies/poster.jpg"
  convert -size 100x80 gradient:red-blue "$MEDIA/Movies/small.jpg"
fi
[ -s "$MEDIA/Movies/poster.jpg" ] || fail "fixture image not created"
[ -s "$MEDIA/Movies/small.jpg" ] || fail "small fixture image not created"

image_dim() {
  if [ "$OS" = "Darwin" ]; then
    sips -g pixelWidth -g pixelHeight "$1" 2>/dev/null | awk '/pixelWidth/{w=$2} /pixelHeight/{h=$2} END{if (w && h) print w "x" h}'
  else
    identify -format '%wx%h' "$1"
  fi
}

start_server
pass "server started"

# --- UI ---------------------------------------------------------------------
curl -fsS "$BASE/" | grep -q "<title>OpenShelf</title>" || fail "UI index missing title"
CT=$(curl -fsS -o /dev/null -w '%{content_type}' "$BASE/public/app.js")
case "$CT" in text/javascript*) ;; *) fail "app.js content-type: $CT" ;; esac
curl -fsS "$BASE/public/style.css" | grep -q "body" || fail "style.css not served"
pass "UI index, app.js and style.css served"

# --- roots add / remove -----------------------------------------------------
ROOTS=$(curl -fsS "$BASE/api/roots")
ROOT_ID=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["roots"][0]["id"])' <<<"$ROOTS")
[ "$ROOT_ID" = "$MEDIA" ] || fail "root id '$ROOT_ID' != '$MEDIA'"
ADD=$(curl -fsS -X POST -H 'Content-Type: application/json' -d "{\"path\":\"$EXTRA\"}" "$BASE/api/roots")
ADD_ID=$(python3 -c 'import json,sys; print(json.load(sys.stdin)["root"]["id"])' <<<"$ADD")
[ "$ADD_ID" = "$EXTRA" ] || fail "added root id '$ADD_ID' != '$EXTRA'"
COUNT=$(curl -fsS "$BASE/api/roots" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)["roots"]))')
[ "$COUNT" = "2" ] || fail "expected 2 roots after add, got $COUNT"
curl -fsS -X DELETE "$BASE/api/roots?id=$(urlenc "$ADD_ID")" | grep -q '"ok":true' || fail "delete root failed"
COUNT=$(curl -fsS "$BASE/api/roots" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)["roots"]))')
[ "$COUNT" = "1" ] || fail "expected 1 root after delete, got $COUNT"
pass "roots add and remove"

# --- browse -----------------------------------------------------------------
BROWSE=$(curl -fsS "$BASE/api/browse?root=$(urlenc "$ROOT_ID")&path=")
grep -q '"name":"Movies"' <<<"$BROWSE" || fail "browse root missing Movies"
BROWSE_M=$(curl -fsS "$BASE/api/browse?root=$(urlenc "$ROOT_ID")&path=Movies")
for n in clip.mp4 empty.mp4 poster.jpg; do
  grep -q "\"name\":\"$n\"" <<<"$BROWSE_M" || fail "browse Movies missing $n"
done
pass "browse lists folders and files"

# --- sort persistence across restart ---------------------------------------
SORT_Q="root=$(urlenc "$ROOT_ID")&path=Movies"
curl -fsS -X PUT -H 'Content-Type: application/json' -d '{"key":"size","dir":"desc"}' "$BASE/api/sort?$SORT_Q" | grep -q '"ok":true' || fail "set sort failed"
SORT=$(curl -fsS "$BASE/api/sort?$SORT_Q")
python3 -c 'import json,sys; d=json.load(sys.stdin); p=d["effective"]["pref"]; assert p["key"]=="size" and p["dir"]=="desc", d' <<<"$SORT" || fail "sort not applied"
stop_server
[ -s "$DATA/sortstore.json" ] || fail "sortstore.json not written"
start_server
SORT2=$(curl -fsS "$BASE/api/sort?$SORT_Q")
python3 -c 'import json,sys; d=json.load(sys.stdin); p=d["own"]; assert p and p["key"]=="size" and p["dir"]=="desc", d' <<<"$SORT2" || fail "sort did not persist across restart"
pass "sort persisted across restart"

# --- streaming --------------------------------------------------------------
STREAM="$BASE/api/stream?root=$(urlenc "$ROOT_ID")&path=Movies/clip.mp4"
ORIG="$MEDIA/Movies/clip.mp4"

curl -fsS -o "$WORK/full.bin" "$STREAM"
cmp "$ORIG" "$WORK/full.bin" || fail "full stream bytes differ"
pass "stream full body matches"

CODE=$(curl -sS -o "$WORK/range.bin" -w '%{http_code}' -H 'Range: bytes=100-199' "$STREAM")
[ "$CODE" = "206" ] || fail "range status $CODE"
dd if="$ORIG" bs=1 skip=100 count=100 of="$WORK/range.expect" 2>/dev/null
cmp "$WORK/range.expect" "$WORK/range.bin" || fail "range bytes differ"
pass "stream Range bytes=100-199 matches"

CODE=$(curl -sS -o "$WORK/suffix.bin" -w '%{http_code}' -H 'Range: bytes=-256' "$STREAM")
[ "$CODE" = "206" ] || fail "suffix status $CODE"
tail -c 256 "$ORIG" > "$WORK/suffix.expect"
cmp "$WORK/suffix.expect" "$WORK/suffix.bin" || fail "suffix bytes differ"
pass "stream suffix bytes=-256 matches"

CODE=$(curl -sS -o /dev/null -w '%{http_code}' -H 'Range: bytes=99999999-' "$STREAM")
[ "$CODE" = "416" ] || fail "unsatisfiable range status $CODE"
pass "stream unsatisfiable range returns 416"

curl -sS --head "$STREAM" > "$WORK/head.txt"
grep -qi '^HTTP/1.1 200' "$WORK/head.txt" || fail "HEAD status"
grep -qi '^Content-Length: 1048576' "$WORK/head.txt" || fail "HEAD content-length"
HEAD_BODY=$(curl -sS --head -o /dev/null -w '%{size_download}' "$STREAM")
[ "$HEAD_BODY" = "0" ] || fail "HEAD returned a body ($HEAD_BODY bytes)"
pass "stream HEAD has headers and no body"

EMPTY="$BASE/api/stream?root=$(urlenc "$ROOT_ID")&path=Movies/empty.mp4"
CODE=$(curl -sS -D "$WORK/empty.hdr" -o "$WORK/empty.bin" -w '%{http_code}' "$EMPTY")
[ "$CODE" = "200" ] || fail "0-byte GET status $CODE"
[ ! -s "$WORK/empty.bin" ] || fail "0-byte GET returned a body"
grep -qi '^Content-Length: 0' "$WORK/empty.hdr" || fail "0-byte GET content-length"
CODE=$(curl -sS -o "$WORK/empty2.bin" -w '%{http_code}' -H 'Range: bytes=0-99' "$EMPTY")
[ "$CODE" = "200" ] || fail "0-byte Range status $CODE"
[ ! -s "$WORK/empty2.bin" ] || fail "0-byte Range returned a body"
pass "0-byte file returns 200 with empty body for GET and Range"

# --- thumbnails (sips on macOS, ImageMagick on Linux) -----------------------
curl -fsS -X PUT -H 'Content-Type: application/json' -d '{"enabled":true,"maxMb":50}' "$BASE/api/thumbs" | grep -q '"enabled":true' || fail "enable thumbs failed"
CODE=$(curl -sS -o "$WORK/thumb.jpg" -w '%{http_code}' "$BASE/api/thumb?root=$(urlenc "$ROOT_ID")&path=Movies/poster.jpg&size=tn")
[ "$CODE" = "200" ] || fail "thumbnail status $CODE"
MAGIC=$(head -c 2 "$WORK/thumb.jpg" | od -An -tx1 | tr -d ' \n')
[ "$MAGIC" = "ffd8" ] || fail "thumbnail is not a JPEG (magic $MAGIC)"
DIM=$(image_dim "$WORK/thumb.jpg")
[ "$DIM" = "160x120" ] || fail "thumbnail dimensions $DIM, expected 160x120"
CODE=$(curl -sS -o "$WORK/small.jpg" -w '%{http_code}' "$BASE/api/thumb?root=$(urlenc "$ROOT_ID")&path=Movies/small.jpg&size=tn")
[ "$CODE" = "200" ] || fail "small thumbnail status $CODE"
DIM_SMALL=$(image_dim "$WORK/small.jpg")
[ "$DIM_SMALL" = "100x80" ] || fail "small thumbnail dimensions $DIM_SMALL, expected 100x80 (no upscaling)"
ls "$DATA/thumbs"/*.jpg >/dev/null 2>&1 || fail "thumbnail not cached in $DATA/thumbs"
if [ "$OS" = "Darwin" ]; then
  pass "thumbnail generated via sips ($DIM and $DIM_SMALL JPEGs)"
else
  pass "thumbnail generated via ImageMagick ($DIM and $DIM_SMALL JPEGs)"
fi

# --- UPnP device.xml and SOAP Browse ---------------------------------------
DEV=$(curl -fsS "$BASE/upnp/device.xml")
grep -q '<friendlyName>' <<<"$DEV" || fail "device.xml missing friendlyName"
grep -q 'urn:schemas-upnp-org:device:MediaServer:1' <<<"$DEV" || fail "device.xml missing deviceType"
grep -q 'uuid:openshelf-blood-' <<<"$DEV" || fail "device.xml missing UDN"
grep -q '<serviceType>urn:schemas-upnp-org:service:ContentDirectory:1</serviceType>' <<<"$DEV" || fail "device.xml missing ContentDirectory"
pass "device.xml served"

SOAP='<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:Browse xmlns:u="urn:schemas-upnp-org:service:ContentDirectory:1"><ObjectID>0</ObjectID><BrowseFlag>BrowseDirectChildren</BrowseFlag><Filter>*</Filter><StartingIndex>0</StartingIndex><RequestedCount>10</RequestedCount><SortCriteria></SortCriteria></u:Browse></s:Body></s:Envelope>'
RESP=$(curl -fsS -X POST -H 'Content-Type: text/xml; charset="utf-8"' -H 'SOAPACTION: "urn:schemas-upnp-org:service:ContentDirectory:1#Browse"' --data "$SOAP" "$BASE/upnp/control")
grep -q '<Result>' <<<"$RESP" || fail "SOAP Browse missing Result"
grep -q 'DIDL-Lite' <<<"$RESP" || fail "SOAP Browse missing DIDL-Lite"
grep -q 'object.container' <<<"$RESP" || fail "SOAP Browse missing container"
grep -q '<TotalMatches>' <<<"$RESP" || fail "SOAP Browse missing TotalMatches"
pass "SOAP Browse returned DIDL-Lite"

# --- SSDP M-SEARCH (best effort: depends on the runner network) ------------
if [ "$OS" = "Darwin" ]; then
  LAN_IP=$(python3 -c 'import socket; s=socket.socket(socket.AF_INET,socket.SOCK_DGRAM); s.connect(("8.8.8.8",80)); print(s.getsockname()[0])' 2>/dev/null || true)
else
  LAN_IP=$(hostname -I 2>/dev/null | awk '{print $1}')
fi
if [ -n "$LAN_IP" ]; then
  if python3 - "$LAN_IP" <<'PY'
import socket, sys, time
lan = sys.argv[1]
msg = ("M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\n"
       "MX: 1\r\nST: urn:schemas-upnp-org:device:MediaServer:1\r\n\r\n").encode()
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.settimeout(1.0)
targets = [(lan, 1900), ("239.255.255.250", 1900)]
deadline = time.time() + 6
while time.time() < deadline:
    for t in targets:
        try:
            s.sendto(msg, t)
        except OSError:
            pass
    try:
        data, addr = s.recvfrom(4096)
    except socket.timeout:
        continue
    text = data.decode("latin-1")
    if ("HTTP/1.1 200 OK" in text
            and "urn:schemas-upnp-org:device:MediaServer:1" in text
            and "LOCATION: http://" in text):
        print("reply from", addr)
        sys.exit(0)
sys.exit(1)
PY
  then
    pass "SSDP M-SEARCH answered"
  else
    echo "SKIP: no SSDP reply on this runner network (multicast/unicast discovery not verified)"
  fi
else
  echo "SKIP: no LAN IPv4 address; SSDP not verified"
fi

stop_server
if grep -i -E "panic|segmentation|trap:" "$WORK/server.log" >/dev/null; then
  fail "server log shows a crash"
fi
pass "server stopped cleanly"
echo "smoke: all checks passed"
