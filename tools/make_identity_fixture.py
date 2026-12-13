from pathlib import Path
from zipfile import ZipFile,ZIP_DEFLATED
import sys
d=Path(sys.argv[1]);d.mkdir(parents=True,exist_ok=True)
for n,b in [('small',b'abc'*300),('large',bytes(range(256))*10000),('short',b'a'),('unicode','Книга тестовая'.encode()*4000)]:
 (d/(n+'.fb2')).write_bytes(b)
 with ZipFile(d/(n+'.fb2.zip'),'w',ZIP_DEFLATED) as z:z.writestr('Книга.fb2',b)
for n in ['multiple','readme']:
 with ZipFile(d/(n+'.fb2.zip'),'w') as z:z.writestr('a.fb2',b'abc');z.writestr('b.fb2' if n=='multiple' else 'readme.txt',b'xyz')
(d/'broken.fb2.zip').write_bytes(b'PK123')
