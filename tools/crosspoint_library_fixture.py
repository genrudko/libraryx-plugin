"""Loopback-only compatibility feed for native Spore pagination tests."""
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from urllib.parse import urlparse,parse_qs
from pathlib import Path
import json,sys
class Handler(BaseHTTPRequestHandler):
    def send(self,status,data):
        b=json.dumps(data).encode()
        self.send_response(status);self.send_header("Content-Type","application/json")
        self.send_header("Content-Length",str(len(b)));self.end_headers();self.wfile.write(b)
    def do_GET(self):
        p=urlparse(self.path);q=parse_qs(p.query)
        if p.path=="/api/v1/capabilities":
            return self.send(200,{"capabilities":{"readerx_crosspoint_library":1,"reading_statistics":True,"reading_statistics_version":1,"reading_statistics_direction":"client_to_server"}})
        if self.headers.get("x-auth-user")!="qa" or self.headers.get("x-auth-key")!="qa-key":
            return self.send(401,{})
        if p.path=="/syncs/documents":return self.send(404,{})
        if p.path=="/api/v1/progress":
            if q.get("limit")!=["500"] or q.get("include_history")!=["1"]:return self.send(400,{"message":"missing query fields"})
            if "cursor" not in q:return self.send(200,{"items":[{"document":"a"*32,"title":"QA One","author":"Test author","percentage":.31,"timestamp":123}],"next":"cursor/with+symbol="})
            if q["cursor"]==["cursor/with+symbol="]:return self.send(200,{"items":[{"document":"b"*32,"title":None,"author":"QA Two","percentage":.75,"timestamp":234}],"next":None})
        return self.send(404,{})
    def log_message(self,fmt,*args):print(fmt%args,flush=True)
server=ThreadingHTTPServer(("127.0.0.1",0),Handler)
Path(sys.argv[1]).write_text(str(server.server_port));server.serve_forever()
