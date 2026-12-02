#!/usr/bin/env python3
"""Stand-in for the Mac's "Share With iPhone" listener, for testing the iOS app without it.

Serves GET /v1/limits behind `Authorization: Bearer <token>` on the LAN port (6737). The body is read
from --file, or fetched from the local loopback API when no file is given.
"""
import argparse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--token", default="test-token")
    parser.add_argument("--port", type=int, default=6737)
    parser.add_argument("--file")
    args = parser.parse_args()

    def body():
        if args.file:
            return open(args.file, "rb").read()
        return urllib.request.urlopen("http://127.0.0.1:6736/v1/limits", timeout=5).read()

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.headers.get("Authorization") != f"Bearer {args.token}":
                return self.reply(401, b'{"error":"unauthorized"}')
            if self.path != "/v1/limits":
                return self.reply(404, b'{"error":"not_found"}')
            self.reply(200, body())

        def reply(self, status, data):
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    print(f"Serving /v1/limits on :{args.port} with token {args.token!r}")
    ThreadingHTTPServer(("0.0.0.0", args.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
