#!/usr/bin/env python3
"""
Proxy server on port 8090.
- /tms/{workspace}/{layer}/{z}/{x}/{y}.png  → flips Y axis and forwards to GeoServer GWC TMS
- everything else                            → forwarded as-is to GeoServer on port 8080
"""
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
import urllib.request
import urllib.error
import re
import os

GS = "http://localhost:8080"


class InternalRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        # Rewrite any external URL back to the internal GeoServer so redirects
        # are followed server-side rather than bounced back to the browser.
        newurl = re.sub(r'^https?://[^/]+', GS, newurl)
        return super().redirect_request(req, fp, code, msg, headers, newurl)


opener = urllib.request.build_opener(InternalRedirect)


class Handler(BaseHTTPRequestHandler):
    def forward(self, method, body=None):
        url = f"{GS}{self.path}"
        req = urllib.request.Request(url, data=body, method=method)
        try:
            with opener.open(req, timeout=30) as r:
                data = r.read()
                ct = r.headers.get("Content-Type", "application/octet-stream")
            self.send_response(200)
            self.send_header("Content-Type", ct)
            self.send_header("Access-Control-Allow-Origin", "*")
            self.end_headers()
            self.wfile.write(data)
        except urllib.error.HTTPError as e:
            self.send_response(e.code)
            self.end_headers()
        except Exception as e:
            self.send_error(502, str(e))

    def do_GET(self):
        m = re.match(r"/tms/([^/]+)/([^/]+)/(\d+)/(\d+)/(\d+)\.png", self.path)
        if not m:
            self.forward("GET")
            return

        ws, layer = m.group(1), m.group(2)
        z, x, y = int(m.group(3)), int(m.group(4)), int(m.group(5))
        tms_y = (1 << z) - 1 - y
        url = f"{GS}/geoserver/gwc/service/tms/1.0.0/{ws}:{layer}@EPSG:900913@png/{z}/{x}/{tms_y}.png"
        try:
            with urllib.request.urlopen(url, timeout=30) as r:
                data = r.read()
            self.send_response(200)
            self.send_header("Content-Type", "image/png")
            self.send_header("Access-Control-Allow-Origin", "*")
            self.end_headers()
            self.wfile.write(data)
        except urllib.error.HTTPError:
            self.send_response(204)
            self.end_headers()
        except Exception as e:
            self.send_error(500, str(e))

    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(length) if length else None
        self.forward("POST", body)

    def log_message(self, *args):
        pass


port = int(os.environ.get("PORT", 8090))
ThreadingHTTPServer(("", port), Handler).serve_forever()
