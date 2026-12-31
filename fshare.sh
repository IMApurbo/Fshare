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
if (( !LOCAL )) && ! command -v ssh >/dev/null; then
  echo "Please install the OpenSSH client (or use -l for LAN only)"; exit 1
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
import os, sys, shutil
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from urllib.parse import unquote, quote

root, port, token, bind = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]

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
  ssh -n -o StrictHostKeyChecking=accept-new -o ServerAliveInterval=30 \
      -o ExitOnForwardFailure=yes -R "80:127.0.0.1:$PORT" serveo.net >"$LOG" 2>&1 &
  TUNNEL=$!
  BASE=""
  for _ in $(seq 30); do
    BASE=$(grep -a 'Forwarding HTTP traffic from' "$LOG" | grep -aoE 'https://[A-Za-z0-9.-]+' | head -n1 || true)
    [[ -n "$BASE" ]] && break
    kill -0 $TUNNEL 2>/dev/null || break
    sleep 1
  done
  [[ -n "$BASE" ]] || { echo "Tunnel failed. Serveo said:"; cat "$LOG"; exit 1; }
fi

URL="$BASE/$TOKEN"
cat <<MSG
${D}----------------------------------------------------${N}
${Y}Folder${N} : $DIR
${Y}URL${N}    : ${G}$URL/${N}
${D}----------------------------------------------------${N}
${C}On the other device:${N}
  List files : curl $URL/
  Download   : curl -f -C - -O $URL/FILENAME
  Upload     : curl -T FILENAME $URL/
  Send folder: tar czf - FOLDER | curl -T - $URL/folder.tar.gz

${D}Press Ctrl+C to stop.${N}
MSG
if (( LOCAL )); then
  wait $SERVER
else
  wait $TUNNEL || true
  echo "Tunnel closed. Run the script again for a new URL."
fi
