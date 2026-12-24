# A small website for the live tests: python3 site.py <folder> <log file>
#
# It prints its port and serves the folder, including parts of files, until its input closes. A
# question mark after the address changes how a file arrives:
#   rate=500000    bytes per second for each connection
#   range=0-999    part of the file, the way large video sites offer it
#   refuse=403     that status instead of the file
#   wait=2         seconds before the answer starts
import http.server
import json
import os
import re
import socketserver
import sys
import threading
import time

ROOT, LOG = os.path.abspath(sys.argv[1]), open(sys.argv[2], "a", buffering=1)
KINDS = {
    "html": "text/html; charset=utf-8", "mp4": "video/mp4", "m4a": "audio/mp4", "webm": "video/webm", "m4s": "video/iso.segment",
    "ts": "video/mp2t", "mpd": "application/dash+xml", "m3u8": "application/vnd.apple.mpegurl", "vtt": "text/vtt", "jpg": "image/jpeg",
}


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *_):
        pass

    def do_HEAD(self):
        self.answer(with_body=False)

    def do_GET(self):
        self.answer(with_body=True)

    def answer(self, with_body):
        path, _, query = self.path.partition("?")
        options = dict(part.split("=", 1) for part in query.split("&") if "=" in part)
        note = {"method": self.command, "path": path, "query": options, "range": self.headers.get("Range"), "at": time.time()}
        LOG.write(json.dumps(note) + "\n")
        time.sleep(float(options.get("wait", 0)))
        file = os.path.normpath(os.path.join(ROOT, path.lstrip("/")))
        if "refuse" in options or not file.startswith(ROOT) or not os.path.isfile(file):
            self.send_response(int(options.get("refuse", 404)))
            self.send_header("Content-Length", "0")
            self.end_headers()
            return

        first, last = 0, os.path.getsize(file) - 1
        if "range" in options:
            start, end = options["range"].split("-")
            first, last = int(start), min(int(end), last)
        asked = re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range") or "")
        if asked:
            size = last - first + 1
            start, end = int(asked[1]), min(int(asked[2] or size - 1), size - 1)
            if start >= size:
                self.send_response(416)
                self.send_header("Content-Range", f"bytes */{size}")
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            self.send_response(206)
            self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
            first, last = first + start, first + end
        else:
            self.send_response(200)
        self.send_header("Content-Length", str(last - first + 1))
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Type", KINDS.get(file.rsplit(".", 1)[-1], "application/octet-stream"))
        # Whoever asks for one file at a time has to hear that the line goes dead. FFmpeg would try to use it again.
        if self.close_connection:
            self.send_header("Connection", "close")
        self.end_headers()
        if with_body:
            self.send(file, first, last - first + 1, float(options.get("rate", 0)))

    def send(self, file, start, left, rate):
        begin, sent = time.monotonic(), 0
        with open(file, "rb") as source:
            source.seek(start)
            while left > 0:
                piece = source.read(min(left, max(1024, int(rate / 20)) if rate else 1 << 18))
                try:
                    self.wfile.write(piece)
                except OSError:
                    self.close_connection = True
                    return
                left -= len(piece)
                sent += len(piece)
                if rate:
                    time.sleep(max(0, sent / rate - (time.monotonic() - begin)))


class Site(http.server.ThreadingHTTPServer):
    daemon_threads = True
    request_queue_size = 128

    def server_bind(self):
        # The usual way also looks up this Mac's name, which can take many seconds.
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = self.server_address[:2]


def stop_with_the_tests():
    sys.stdin.buffer.read()
    os._exit(0)


site = Site(("127.0.0.1", 0), Handler)
threading.Thread(target=stop_with_the_tests, daemon=True).start()
print(site.server_port, flush=True)
site.serve_forever()
