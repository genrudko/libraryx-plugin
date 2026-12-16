"""Export the owner's existing index to the private DAV collection.
No book content, signed download URL, account credential or server secret
is included; never commit the generated owner-specific JSON to GitHub.
"""
import argparse, datetime, importlib.util, json, os, re, tempfile
from pathlib import Path
from urllib.parse import quote

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--library-module",type=Path,required=True)
    parser.add_argument("--output",type=Path,required=True)
    args=parser.parse_args()
    spec=importlib.util.spec_from_file_location("vigilante_library",args.library_module)
    lib=importlib.util.module_from_spec(spec);spec.loader.exec_module(lib)
    collections={root:{"url":"https://webdav.yandex.ru/"+quote(root.removeprefix("disk:/"),safe="/")+"/","books":[]} for root in lib.ROOTS}
    with lib.conn() as db:
        rr=lib.rows(db)
        for row in rr:
            if not lib.book(row):continue
            root=row["root"];prefix=root+"/"
            if root not in collections or not row["path"].startswith(prefix):continue
            sha=row["sha"]
            size=row["size"]
            if not isinstance(sha,str) or not re.fullmatch(r"[a-fA-F0-9]{64}",sha) or not isinstance(size,int) or not 0<size<=256*1024*1024:continue
            record=lib.present(row)
            collections[root]["books"].append(dict(
                object=row["path"][len(prefix):],size=size,sha256=sha.lower(),
                modified=record["modified"],title=record["title"],authors=record["author"],
                series=record["series"],number=record["number"],metadata=record["metadata"]))
    result={"schema":1,"generated_at":datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "collections":[dict(c,books=sorted(c["books"],key=lambda x:x["object"])) for c in collections.values()]}
    out=args.output
    if out.exists():
        if out.is_symlink() or not out.is_file():raise ValueError("unsafe export destination")
        old=json.loads(out.read_text())
        if old.get("schema")!=1 or not isinstance(old.get("collections"),list):raise ValueError("refusing to overwrite unrelated file")
    data=json.dumps(result,ensure_ascii=False,separators=(",",":")).encode()
    if len(data)>8*1024*1024:raise ValueError("catalog size limit")
    fd,tmp=tempfile.mkstemp(prefix=".libraryx-index-",suffix=".part",dir=out.parent)
    try:
        with os.fdopen(fd,"wb") as f:f.write(data);f.flush();os.fsync(f.fileno())
        os.replace(tmp,out)
    finally:
        if os.path.exists(tmp):os.unlink(tmp)
    print("Exported",sum(len(c["books"]) for c in result["collections"]),"books,",len(data),"bytes")
if __name__=="__main__":main()
