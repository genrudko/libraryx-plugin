"""Private loopback fixture: a read-only DAV collection with nested UTF-8 paths."""
import base64,hashlib,json,ssl,sys,xml.sax.saxutils as X
from pathlib import Path
from urllib.parse import urlsplit,unquote,quote
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
root=Path(sys.argv[1])
class H(BaseHTTPRequestHandler):
    def reply(self,status,data=b"",headers=None):
        self.send_response(status)
        for k,v in (headers or {}).items():self.send_header(k,v)
        self.send_header("Content-Length",str(len(data)));self.end_headers()
        if data:self.wfile.write(data)
    def target(self):
        if self.headers.get("Authorization")!="Basic "+base64.b64encode(b"qa:synthetic-library-password").decode():
            self.reply(401);return
        path=unquote(urlsplit(self.path).path)
        if not path.startswith("/Books/"):self.reply(404);return
        f=root/path.removeprefix("/Books/")
        if not f.resolve().is_relative_to(root.resolve()) or not f.exists():self.reply(404);return
        return path,f
    def do_PROPFIND(self):
        t=self.target()
        if not t:return
        p,f=t;self.rfile.read(int(self.headers.get("Content-Length",0)))
        if not f.is_dir() or self.headers.get("Depth")!="1":return self.reply(400)
        out=[]
        for item in [f,*sorted(f.iterdir())]:
            isdir=item.is_dir();path="/Books/"+item.relative_to(root).as_posix().removeprefix("./")
            if item==root:path="/Books/"
            elif isdir:path+="/"
            href=X.escape(quote(path,safe="/"))
            etag=hashlib.sha256(item.read_bytes()).hexdigest() if not isdir else ""
            prop="<d:collection/>" if isdir else ""
            out.append(f'<d:response><d:href>{href}</d:href><d:propstat><d:prop><d:resourcetype>{prop}</d:resourcetype><d:getcontentlength>{item.stat().st_size}</d:getcontentlength><d:getetag>"{etag}"</d:getetag><d:getlastmodified>Thu, 17 Dec 2026 00:00:00 GMT</d:getlastmodified></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>')
        self.reply(207,('<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">'+''.join(out)+'</d:multistatus>').encode())
    def do_GET(self):
        t=self.target()
        if not t:return
        _,f=t
        if not f.is_file():return self.reply(404)
        self.reply(200,f.read_bytes())
    def log_message(self,fmt,*args):print(fmt%args,flush=True)
server=ThreadingHTTPServer(("127.0.0.1",0),H)
ctx=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER);ctx.load_cert_chain(sys.argv[2],sys.argv[3])
server.socket=ctx.wrap_socket(server.socket,server_side=True)
Path(sys.argv[4]).write_text(str(server.server_port));server.serve_forever()
