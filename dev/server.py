#!/usr/bin/env python3
"""Serve the page against the local Supabase instead of production.

Lets you try every flow (create, join, draw, undo...) without touching the
real family data, using the same SQL that runs in production.

    supabase start -x gotrue,realtime,storage-api,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor
    python3 dev/server.py [port]

Then open http://localhost:8791
"""
import json, os, re, subprocess, sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8791


def local_supabase():
    out = subprocess.run(["supabase", "status", "-o", "json"], cwd=ROOT, capture_output=True, text=True).stdout
    url = json.loads(out[out.index("{"):])["API_URL"]
    # With auth excluded the CLI does not print the keys; the local gateway has its publishable one
    kong = subprocess.run(["docker", "exec", "supabase_kong_santa", "cat", "/home/kong/kong.yml"], capture_output=True, text=True).stdout
    return url, re.search(r"sb_publishable_[A-Za-z0-9_-]+", kong).group(0)


API_URL, ANON_KEY = local_supabase()


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("?")[0]
        if path in ("/", "/index.html"):
            body = open(os.path.join(ROOT, "index.html"), encoding="utf-8").read()
            body = re.sub(r'const SUPABASE_URL = "[^"]*"', f'const SUPABASE_URL = "{API_URL}"', body)
            body = re.sub(r'const SUPABASE_KEY = "[^"]*"', f'const SUPABASE_KEY = "{ANON_KEY}"', body)
            body, ctype = body.encode(), "text/html; charset=utf-8"
        elif re.fullmatch(r"/s/[a-f0-9]{8,64}/?", path):
            # Like 404.html on GitHub Pages; the WhatsApp card itself is tested with npm test
            self.send_response(302)
            self.send_header("Location", "/#g=" + path.split("/")[2])
            self.end_headers()
            return
        else:
            return self.send_error(404)
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.end_headers()
        self.wfile.write(body)


if __name__ == "__main__":
    print(f"http://localhost:{PORT} -> {API_URL}")
    ThreadingHTTPServer(("localhost", PORT), H).serve_forever()
