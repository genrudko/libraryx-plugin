"""Loopback-only HTTPS WebDAV fixture, synthetic credentials and archives."""
import base64, json, os, re, ssl, sys, time
from pathlib import Path
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse
root=Path(sys.argv[1]);root.mkdir(exist_ok=True)
class H(BaseHTTPRequestHandler):
    def auth(self):
        if self.headers.get("Authorization")!="Basic "+base64.b64encode(b"qa:qa-test-password").decode():
            self.response(401);return False
        return True
    def response(self,code,body=b"",headers=None):
        self.send_response(code)
        for k,v in (headers or {}).items():self.send_header(k,v)
        self.send_header("Content-Length",str(len(body)));self.end_headers()
        if body:self.wfile.write(body)
    def name(self):
        p=urlparse(self.path).path
        if not p.startswith("/backups/"):return None
        name=p[len("/backups/"):]
        return name if re.fullmatch(r"[a-zA-Z0-9.-]{1,160}",name) else None
    def do_PROPFIND(self):
        if not self.auth():return
        self.rfile.read(int(self.headers.get("Content-Length",0)))
        if self.path!="/backups/":return self.response(404)
        rows=['<d:response><d:href>/backups/</d:href></d:response>']
        for p in root.iterdir():
            if p.is_file():rows.append(f'<d:response><d:href>/backups/{p.name}</d:href><d:propstat><d:prop><d:getcontentlength>{p.stat().st_size}</d:getcontentlength></d:prop></d:propstat></d:response>')
        rows.append('<d:response><d:href>https://untrusted.invalid/evil.zip.rxcloud</d:href></d:response>')
        self.response(207,('<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">'+''.join(rows)+'</d:multistatus>').encode())
    def do_PUT(self):
        if not self.auth():return
        n=self.name()
        if not n:return self.response(400)
        p=root/n
        if p.exists():return self.response(412)
        b=self.rfile.read(int(self.headers.get("Content-Length",0)))
        if not (b.startswith(b"RXCB0001") or b.startswith(b"PK\x03\x04")):return self.response(400)
        p.write_bytes(b);time.sleep(1.2);self.response(201)
    def do_HEAD(self):
        if not self.auth():return
        n=self.name()
        if not n or not (root/n).is_file():return self.response(404)
        self.send_response(200)
        self.send_header("Content-Length",str((root/n).stat().st_size))
        self.end_headers()
    def do_GET(self):
        if not self.auth():return
        n=self.name()
        if not n or not (root/n).is_file():return self.response(404)
        data=(root/n).read_bytes()
        self.send_response(200);self.send_header("Content-Length",str(len(data)));self.end_headers()
        time.sleep(0.7)
        for i in range(0,len(data),262144):
            self.wfile.write(data[i:i+262144]);self.wfile.flush();time.sleep(0.08)
        time.sleep(0.7)
    def do_MOVE(self):
        if not self.auth():return
        n=self.name();dest=urlparse(self.headers.get("Destination","")).path
        d=dest.removeprefix("/backups/")
        if not n or not re.fullmatch(r"[a-zA-Z0-9.-]+",d) or self.headers.get("Overwrite")!="F":return self.response(400)
        if (root/d).exists():return self.response(412)
        (root/n).rename(root/d);self.response(201)
    def do_DELETE(self):
        if not self.auth():return
        n=self.name()
        if not n or not n.endswith(".part"):return self.response(403)
        (root/n).unlink(missing_ok=True);self.response(204)
    def log_message(self,fmt,*args):print(fmt%args,flush=True)
server=ThreadingHTTPServer(("127.0.0.1",0),H)
ctx=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER);ctx.load_cert_chain(sys.argv[2],sys.argv[3])
server.socket=ctx.wrap_socket(server.socket,server_side=True)
Path(sys.argv[4]).write_text(str(server.server_port))
server.serve_forever()
