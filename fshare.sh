#!/usr/bin/env bash
# Fshare by IMApurbo - send/receive files over the internet. The other side needs only curl.
# Usage: ./fshare.sh [-l] [folder] [port]     -l = local network only (no tunnel)
set -euo pipefail

if [[ -t 1 ]]; then C=$'\e[1;36m'; G=$'\e[1;32m'; Y=$'\e[1;33m'; D=$'\e[2m'; N=$'\e[0m'
else C=""; G=""; Y=""; D=""; N=""; fi

banner() {
  printf '%s' "$C"
  cat <<'ART'

   _____ ____  _
  |  ___/ ___|| |__   __ _ _ __ ___
  | |_  \___ \| '_ \ / _` | '__/ _ \
  |  _|  ___) | | | | (_| | | |  __/
  |_|   |____/|_| |_|\__,_|_|  \___|
ART
  printf '%s  %sSend & receive files with just curl%s\n' "$N" "$G" "$N"
  printf '  %sDeveloped by IMApurbo%s\n\n' "$Y" "$N"
}
banner

LOCAL=0
[[ "${1:-}" == "-l" ]] && { LOCAL=1; shift; }
DIR="${1:-./shared}"
PORT="${2:-8000}"

command -v python3 >/dev/null || { echo "Please install python3"; exit 1; }
if (( !LOCAL )) && ! command -v cloudflared >/dev/null; then
  echo "cloudflared not found. Install it (or use -l for LAN only):"
  echo "  https://github.com/cloudflare/cloudflared/releases"
  exit 1
fi

mkdir -p "$DIR"
TOKEN=$(python3 -c 'import secrets; print(secrets.token_urlsafe(12))')
LOG=$(mktemp)
SERVER=""; TUNNEL=""
cleanup() { kill $SERVER $TUNNEL 2>/dev/null || true; rm -f "$LOG"; }
trap cleanup EXIT
trap 'exit 0' INT TERM

BIND=127.0.0.1; (( LOCAL )) && BIND=0.0.0.0

python3 - "$DIR" "$PORT" "$TOKEN" "$BIND" <<'PY' &
import os, sys, shutil, re
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from urllib.parse import unquote, quote

root, port, token, bind = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]

CLIENT = r'''#!/usr/bin/env bash
FS_URL="__URL__"

_fs_enc() {
  local LC_ALL=C s="$1" i c
  for (( i=0; i<${#s}; i++ )); do
    c=${s:i:1}
    case $c in
      [a-zA-Z0-9._~-]) printf '%s' "$c" ;;
      *) printf '%%%02X' "$(( $(printf '%d' "'$c") & 255 ))" ;;
    esac
  done
}

_fs_run() {  # $1 = label, rest = curl arguments. Spins while curl works.
  (
    log=$(mktemp); out=$(mktemp); label="$1"; shift
    curl -f -# "$@" >"$out" 2>"$log" &
    pid=$!
    trap 'kill $pid 2>/dev/null; rm -f "$log" "$out"; printf "\n"; exit 130' INT TERM
    frames='-\|/'; i=0; pct="0.0%"
    while kill -0 $pid 2>/dev/null; do
      new=$(tail -c 200 "$log" | tr '\r' '\n' | grep -oE '[0-9]+\.[0-9]%' | tail -n1)
      pct=${new:-$pct}
      printf '\r\e[K\e[1;36m%s\e[0m %s %s' "${frames:i++%4:1}" "$label" "$pct"
      sleep 0.1
    done
    wait $pid; rc=$?
    printf '\r\e[K'
    if (( rc == 0 )); then
      msg=$(cat "$out"); printf '\e[1;32m[OK]\e[0m %s done. %s\n' "$label" "$msg"
    else
      printf '\e[1;31m[FAILED]\e[0m %s\n' "$label"
      tr '\r' '\n' <"$log" | grep '^curl:'
    fi
    rm -f "$log" "$out"
    exit $rc
  )
}

fls() { curl -fsS "$FS_URL/"; }

fsend() {
  local p="$1" tmp="" out rc=0 name
  [[ -e "$p" ]] || { echo "Not found: $p"; return 1; }
  name=$(basename "$p")
  if [[ -d "$p" ]]; then
    tmp=$(mktemp) && tar czf "$tmp" -C "$(dirname "$p")" "$name" || return 1
    p="$tmp"; name="$name.tar.gz"
  fi
  if (( $(wc -c < "$p") > 100000000 )); then
    echo "Over 100 MB: Cloudflare will reject it. Split it first (split -b 90M)."
    rc=1
  else
    _fs_run "Uploading $name" -T "$p" "$FS_URL/$(_fs_enc "$name")" || rc=1
  fi
  [[ -n "$tmp" ]] && rm -f "$tmp"
  return $rc
}

fget() {
  local n="$1"
  [[ -n "$n" ]] || { echo "Usage: fget FILENAME"; return 1; }
  [[ -e "$n" ]] && { echo "$n already exists here"; return 1; }
  if _fs_run "Downloading $n" -C - -o "$n.part" "$FS_URL/$(_fs_enc "$n")" && mv "$n.part" "$n"; then
    return 0
  fi
  echo "Run it again to resume."; return 1
}

printf '\e[1;36mFshare\e[0m by IMApurbo ready:  fls | fsend FILE | fget NAME\n'
'''

class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def reply(self, code, text):
        data = text.encode()
        self.send_response(code)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        if code >= 400:  # request body may be unread, so drop the connection
            self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(data)

    def name(self):
        parts = self.path.split("?")[0].split("/", 2)
        if len(parts) < 2 or parts[1] != token:
            return None
        n = unquote(parts[2]) if len(parts) > 2 else ""
        if "/" in n or "\\" in n or "\0" in n or n.startswith("."):
            return None
        return n

    def do_GET(self):
        n = self.name()
        if n is None:
            return self.reply(404, "not found\n")
        if n == "@fs":
            host = self.headers.get("Host", "")
            if not re.fullmatch(r"[A-Za-z0-9.:-]+", host):
                return self.reply(400, "bad host\n")
            scheme = "https" if host.endswith(".trycloudflare.com") else "http"
            return self.reply(200, CLIENT.replace("__URL__", f"{scheme}://{host}/{token}"))
        if n == "":
            files = sorted(f for f in os.listdir(root)
                           if os.path.isfile(os.path.join(root, f)) and not f.startswith("."))
            return self.reply(200, "".join(
                f"{os.path.getsize(os.path.join(root, f)):>12}  {quote(f)}\n" for f in files) or "(empty)\n")
        p = os.path.join(root, n)
        if not os.path.isfile(p):
            return self.reply(404, "no such file\n")
        size, start = os.path.getsize(p), 0
        r = self.headers.get("Range", "")
        if r.startswith("bytes=") and r.endswith("-") and r[6:-1].isdigit():
            start = int(r[6:-1])
        if start and start >= size:
            return self.reply(416, "already complete\n")
        self.send_response(206 if start else 200)
        if start:
            self.send_header("Content-Range", f"bytes {start}-{size-1}/{size}")
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(size - start))
        self.end_headers()
        with open(p, "rb") as f:
            f.seek(start)
            shutil.copyfileobj(f, self.wfile)

    def copy(self, out, left):
        while left:
            b = self.rfile.read(min(left, 1 << 20))
            if not b:
                raise IOError("connection lost")
            out.write(b)
            left -= len(b)

    def do_PUT(self):
        n = self.name()
        if not n:
            return self.reply(400, "bad URL or file name\n")
        base, ext = os.path.splitext(n)
        final, i = n, 1
        while os.path.exists(os.path.join(root, final)):
            final, i = f"{base}_{i}{ext}", i + 1
        tmp = os.path.join(root, f".{final}.partial")
        try:
            with open(tmp, "wb") as out:
                if "chunked" in self.headers.get("Transfer-Encoding", "").lower():
                    while True:
                        size = int(self.rfile.readline().split(b";")[0], 16)
                        if size == 0:
                            while self.rfile.readline().strip():
                                pass
                            break
                        self.copy(out, size)
                        self.rfile.readline()
                else:
                    self.copy(out, int(self.headers["Content-Length"]))
            os.replace(tmp, os.path.join(root, final))
        except Exception as e:
            if os.path.exists(tmp):
                os.remove(tmp)
            print(f"upload interrupted: {n} ({e}). Send it again.", flush=True)
            return self.reply(500, f"upload failed: {e}\n")
        print(f"received: {final}", flush=True)
        self.reply(201, f"saved as {final}\n")

    def log_message(self, *args):
        pass

class Server(ThreadingHTTPServer):
    def handle_error(self, request, client_address):
        e = sys.exc_info()[1]
        if isinstance(e, ConnectionError):
            print("connection closed by the other side", flush=True)
        else:
            super().handle_error(request, client_address)

Server((bind, port), H).serve_forever()
PY
SERVER=$!
sleep 1
kill -0 $SERVER 2>/dev/null || { echo "Server failed to start (port $PORT busy?)"; exit 1; }

if (( LOCAL )); then
  IP=$(hostname -I 2>/dev/null | awk '{print $1}' || true)
  BASE="http://${IP:-localhost}:$PORT"
else
  cloudflared tunnel --url "http://127.0.0.1:$PORT" >"$LOG" 2>&1 &
  TUNNEL=$!
  BASE=""
  for _ in $(seq 30); do
    BASE=$(grep -aoE 'https://[a-z0-9-]+\.trycloudflare\.com' "$LOG" | grep -v '//api\.' | head -n1 || true)
    [[ -n "$BASE" ]] && break
    kill -0 $TUNNEL 2>/dev/null || break
    sleep 1
  done
  [[ -n "$BASE" ]] || { echo "Tunnel failed:"; cat "$LOG"; exit 1; }
fi

URL="$BASE/$TOKEN"
cat <<MSG
${D}----------------------------------------------------${N}
${Y}Folder${N} : $DIR
${Y}URL${N}    : ${G}$URL/${N}
${D}----------------------------------------------------${N}
${C}On the other device (with animation):${N}
  source <(curl -fsS $URL/@fs)
  fls              # list files
  fsend FILE       # upload a file or folder
  fget NAME        # download

${C}Or plain curl:${N}
  curl -# -O $URL/FILENAME
  curl -# -T FILENAME $URL/

${D}Press Ctrl+C to stop.${N}
MSG
if (( LOCAL )); then
  wait $SERVER
else
  wait $TUNNEL || true
  echo "Tunnel closed. Run the script again for a new URL."
fi
