"""Loopback-only OPDS feed and synthetic book; no external access."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse, parse_qs
import sys
book=Path(sys.argv[1]).read_bytes()
class H(BaseHTTPRequestHandler):
    def do_GET(self):
        p=urlparse(self.path)
        if p.path=="/search":
            if parse_qs(p.query).get("q")!=["QA query"]:
                self.send_error(400);return
            b=b'''<?xml version="1.0" encoding="UTF-8"?><feed xmlns="http://www.w3.org/2005/Atom"><id>urn:qa</id><title>QA result</title><updated>2026-01-01T00:00:00Z</updated><entry><id>urn:qa:book</id><title>QA network book</title><updated>2026-01-01T00:00:00Z</updated><author><name>Test Author</name></author><link rel="http://opds-spec.org/acquisition/open-access" type="application/x-fictionbook+xml" href="/book.fb2"/></entry></feed>'''
            mime="application/atom+xml;profile=opds-catalog"
        elif p.path=="/book.fb2":
            b=book;mime="application/x-fictionbook+xml"
        else:
            self.send_error(404);return
        self.send_response(200);self.send_header("Content-Type",mime);self.send_header("Content-Length",str(len(b)));self.end_headers();self.wfile.write(b)
    def log_message(self,fmt,*args): print(fmt%args,flush=True)
server=ThreadingHTTPServer(("127.0.0.1",0),H)
Path(sys.argv[2]).write_text(str(server.server_port))
server.serve_forever()
