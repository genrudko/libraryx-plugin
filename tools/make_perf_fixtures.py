"""Generate 3000 actual ZIP/FB2 documents with varied metadata and bodies."""
import sys,zipfile,random,base64,struct,zlib
from pathlib import Path
root=Path(sys.argv[1])
root.mkdir(parents=True,exist_ok=True)
rng=random.Random(3017)
# Real PNG, deterministic noise approximates compressed cover payload size.
def chunk(tag,b):return struct.pack('>I',len(b))+tag+b+struct.pack('>I',zlib.crc32(tag+b)&0xffffffff)
cover=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',240,320,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(b''.join(b'\0'+rng.randbytes(720) for _ in range(320))))+chunk(b'IEND',b'')
cover=base64.b64encode(cover).decode()
words="ветер море земля история город книга дорога человек ночь свет".split()
for i in range(3000):
    d=root/f"{i//250:02d}"
    d.mkdir(exist_ok=True)
    path=d/f"book-{i:04d}.fb2.zip"
    if path.exists():continue
    body=''.join('<p>'+' '.join(rng.choices(words,k=80))+'</p>' for _ in range(160+i%40))
    xml=f'''<?xml version="1.0" encoding="UTF-8"?><FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0" xmlns:l="http://www.w3.org/1999/xlink"><description><title-info><genre>sf</genre><author><first-name>Иван</first-name><last-name>Автор {i%300:03}</last-name></author><book-title>Тестовая книга {i:04}</book-title><annotation><p>Тестовая аннотация {i}</p></annotation><date>2020</date><lang>ru</lang><sequence name="Серия {i%120:03}" number="{i//120+1}"/><coverpage><image l:href="#cover.png"/></coverpage></title-info><document-info><id>perf-{i}</id><version>1.0</version></document-info></description><body><section>{body}</section></body><binary id="cover.png" content-type="image/png">{cover}</binary></FictionBook>'''
    with zipfile.ZipFile(path,'w',zipfile.ZIP_DEFLATED,compresslevel=3) as z:z.writestr(f"book-{i:04d}.fb2",xml)

# Optional-field regression specimens, separate from the 3000-book benchmark.
optional=root.parent/"optional-lab"
optional.mkdir(exist_ok=True)
for name,extra in {
    "complete": '<annotation><p>Описание.</p></annotation><sequence name="Серия" number="2"/>',
    "standalone": '<annotation><p>Описание.</p></annotation>',
    "no_annotation": '<sequence name="Серия" number="2"/>',
    "bare_optional": '',
    "source_title": '</title-info><src-title-info><book-title>Source</book-title><annotation><p>Source annotation</p></annotation><sequence name="Source series" number="8"/></src-title-info><title-info>',
}.items():
    xml=f'''<?xml version="1.0" encoding="UTF-8"?><FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0"><description><title-info><genre>sf</genre><author><first-name>Иван</first-name><last-name>Петров</last-name></author><book-title>{name}</book-title><date>2019</date><lang>ru</lang>{extra}</title-info><document-info><id>{name}</id><version>1.0</version></document-info></description><body><section><p>Тестовая страница.</p></section></body></FictionBook>'''
    with zipfile.ZipFile(optional/(name+".fb2.zip"),"w",zipfile.ZIP_DEFLATED) as z:
        z.writestr(name+".fb2",xml)
