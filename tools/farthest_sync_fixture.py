"""Two independent native sync endpoints on loopback; synthetic positions only."""
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from pathlib import Path
import json,sys,threading,time
root=Path(sys.argv[1])
def handler(name):
    class H(BaseHTTPRequestHandler):
        def send(self,status,data):
            b=json.dumps(data).encode()
            self.send_response(status);self.send_header("Content-Type","application/json");self.send_header("Content-Length",str(len(b)));self.end_headers();self.wfile.write(b)
        def do_GET(self):
            if self.path.startswith("/syncs/progress/"):
                try:r=json.loads((root/(name+".json")).read_text())
                except (OSError,ValueError):r={}
                time.sleep(.15)
                return self.send(r.pop("_status",200),r)
            if self.path=="/users/auth":return self.send(200,{"authorized":True})
            self.send(404,{})
        def do_PUT(self):
            (root/"unexpected-put").touch()
            self.send(500,{})
        def log_message(self,fmt,*args):print(name,fmt%args,flush=True)
    return H
servers=[ThreadingHTTPServer(("127.0.0.1",0),handler(n)) for n in ("a","b")]
(root/"sync-ports").write_text(" ".join(str(s.server_port) for s in servers))
for s in servers:threading.Thread(target=s.serve_forever,daemon=True).start()
threading.Event().wait()
