"""Loopback CrossPoint-compatible progress fixture, synthetic identities only."""
import json, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
base=Path(sys.argv[1]); port=int(sys.argv[2])
records={}; seq=0
class Handler(BaseHTTPRequestHandler):
    def send(self,status,data):
        raw=json.dumps(data,ensure_ascii=False).encode()
        self.send_response(status);self.send_header('Content-Type','application/json')
        self.send_header('Content-Length',str(len(raw)));self.end_headers();self.wfile.write(raw)
    def do_GET(self):
        if self.path.startswith('/syncs/progress/'):
            doc=self.path.rsplit('/',1)[1]
            rows=[v for (d,i),v in records.items() if d==doc]
            self.send(200,max(rows,key=lambda x:x['_seq']) if rows else {})
        elif self.path=='/users/auth':self.send(200,{'authorized':'OK'})
        else:self.send(404,{})
    def do_PUT(self):
        global seq
        data=json.loads(self.rfile.read(int(self.headers['Content-Length'])))
        if self.path!='/syncs/progress':return self.send(404,{})
        with (base/'requests.jsonl').open('a') as f:f.write(json.dumps(data,ensure_ascii=False)+'\n')
        mode=(base/'mode').read_text().strip()
        if mode=='metadata-fallback' and data.get('metadata') is not None:
            return self.send(422,{'message':'fixture metadata rejected'})
        if mode=='error':return self.send(500,{'message':'fixture failure'})
        seq+=1;records[(data['document'],data['device_id'])]={**data,'timestamp':int(time.time()),'_seq':seq}
        (base/'records.json').write_text(json.dumps(list(records.values()),ensure_ascii=False))
        self.send(200,{'document':data['document'],'timestamp':int(time.time())})
    def log_message(self,fmt,*args):print(fmt%args,flush=True)
ThreadingHTTPServer(('127.0.0.1',port),Handler).serve_forever()
