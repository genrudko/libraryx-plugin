"""Private loopback fixture; synthetic progress only, no external traffic."""
import json,sys,time
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
from pathlib import Path
p=Path(sys.argv[1]);port=int(sys.argv[2])
records={}
class Handler(BaseHTTPRequestHandler):
    def send(self,status,data):
        raw=json.dumps(data).encode()
        self.send_response(status);self.send_header('Content-Type','application/json');self.send_header('Content-Length',str(len(raw)));self.end_headers();self.wfile.write(raw)
    def do_GET(self):
        if self.path.startswith('/syncs/progress/'):
            doc=self.path.split('/')[-1]
            mode=p.read_text().strip() if p.exists() else 'ok'
            time.sleep(.15)
            if mode=='unauthorized':return self.send(401,{'message':'Unauthorized'})
            if mode=='empty':return self.send(200,{})
            return self.send(200,records.get(doc,{}))
        if self.path=='/users/auth':return self.send(200,{'authorized':True})
        if self.path=='/api/v1/capabilities':return self.send(404,{})
        return self.send(404,{})
    def do_PUT(self):
        data=json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        if self.path=='/syncs/progress':
            mode=p.read_text().strip() if p.exists() else 'ok'
            time.sleep(.2)
            if mode=='unauthorized':return self.send(401,{'message':'Unauthorized'})
            if mode=='error':return self.send(500,{'message':'test failure'})
            records[data['document']]={**data,'timestamp':int(time.time())}
            return self.send(200,{'document':data['document']})
        return self.send(404,{})
    def log_message(self,fmt,*args): print(fmt%args,flush=True)
ThreadingHTTPServer(('127.0.0.1',port),Handler).serve_forever()
