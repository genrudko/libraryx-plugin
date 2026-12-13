"""Generate disposable legal synthetic books and exact v4 SQLite fixture."""
import os, re, sqlite3, sys, zipfile
from pathlib import Path
base=Path(sys.argv[1]).resolve()
assert (base/"storage-v4.lua").is_file(), "dedicated lab with v4 schema fixture required"
root=base/"Books"
root.mkdir(exist_ok=True,parents=True)
def fb(title,first="Иван",last="Петров",seq=""):
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0"><description><title-info><genre>sf</genre><genre>history</genre><author><first-name>{first}</first-name><middle-name>Сергеевич</middle-name><last-name>{last}</last-name><nickname>Перо</nickname></author><author><nickname>Другой автор</nickname></author><book-title>{title}</book-title><annotation><p>Первая строка.</p><p>Вторая строка.</p></annotation><date value="2009-01-02">2009</date><lang>rus</lang>{seq}</title-info><publish-info><book-name>{title}</book-name><publisher>Тестовое издательство</publisher><year>2021</year><isbn>9781234567890</isbn></publish-info><document-info><author><nickname>Редактор</nickname></author><date value="2020-01-01">2020</date><id>urn:qa:{title}</id><version>2.1</version></document-info></description><body><section><p>Тестовая страница.</p></section></body></FictionBook>'''
a=fb("Альфа",seq='<sequence name="Главная серия" number="2"><sequence name="Вложенная" number="7.5"/></sequence><sequence name="Вторая серия" number="8"/>')
b=fb("Бета",seq='<sequence name="Главная серия" number="9"/><sequence name="Вторая серия" number="1"/>')
(root/"alpha.fb2").write_text(a)
(root/"beta.fb2").write_text(b)
with zipfile.ZipFile(root/"packed.fb2.zip","w",zipfile.ZIP_DEFLATED) as z:
    z.writestr("folder/packed.fb2",fb("Упакованная",first="Пётр",last="Смирнов",seq='<sequence name="Архивная" number="4"/>'))
with zipfile.ZipFile(root/"multi.zip","w",zipfile.ZIP_DEFLATED) as z:
    z.writestr("a.fb2",fb("Архив А"))
    z.writestr("b.fb2",fb("Архив Б"))
archive_lab=base/"archive-lab"
archive_lab.mkdir(exist_ok=True)
with zipfile.ZipFile(archive_lab/"two.fb2.zip","w") as z:
    z.writestr("a.fb2",a);z.writestr("b.fb2",b)
with zipfile.ZipFile(archive_lab/"readme-first.fb2.zip","w") as z:
    z.writestr("README.txt","Not a book");z.writestr("a.fb2",a)
def epub(path,version,metadata):
    with zipfile.ZipFile(path,"w") as z:
        z.writestr("mimetype","application/epub+zip",compress_type=zipfile.ZIP_STORED)
        z.writestr("META-INF/container.xml",'<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>')
        z.writestr("OPS/content.opf",f'''<package version="{version}" xmlns="http://www.idpf.org/2007/opf" unique-identifier="uid"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:opf="http://www.idpf.org/2007/opf">{metadata}</metadata><manifest><item id="c" href="c.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="c"/></spine></package>''')
        z.writestr("OPS/c.xhtml",'<html xmlns="http://www.w3.org/1999/xhtml"><head><title>QA</title></head><body><p>QA book content.</p></body></html>')
common='<dc:identifier id="uid">urn:isbn:9781234567890</dc:identifier><dc:language>en</dc:language><dc:publisher>QA Press</dc:publisher><dc:date>2019-03-01</dc:date><dc:subject>SF</dc:subject><dc:description>QA annotation</dc:description>'
epub(root/"classic.epub","2.0",common+'<dc:title>Classic</dc:title><dc:creator opf:role="aut" opf:file-as="Writer, A">A Writer</dc:creator><meta name="calibre:series" content="Calibre Series"/><meta name="calibre:series_index" content="3.5"/>')
epub(root/"modern.epub","3.0",common+'<dc:title>Modern</dc:title><dc:creator id="a">A Writer</dc:creator><meta refines="#a" property="role">aut</meta><meta refines="#a" property="file-as">Writer, A</meta><meta id="s" property="belongs-to-collection">EPUB Series 1</meta><meta refines="#s" property="collection-type">series</meta><meta refines="#s" property="group-position">2.5</meta><meta id="t" property="belongs-to-collection">EPUB Series 2</meta><meta refines="#t" property="collection-type">series</meta><meta refines="#t" property="group-position">12</meta>')
# legacy SQLite exact DDL, with stable id, history, favorite.
dbpath=base/"config/koreader/settings/libraryx.sqlite3"
dbpath.parent.mkdir(exist_ok=True,parents=True)
for path in [dbpath,Path(str(dbpath)+"-wal"),Path(str(dbpath)+"-shm")]:
    path.unlink(missing_ok=True)
schema=re.search(r"local SCHEMA = \[\[(.*?)\]\]",(base/"storage-v4.lua").read_text(),re.S).group(1)
conn=sqlite3.connect(dbpath)
conn.executescript(schema)
stat=(root/"alpha.fb2").stat()
conn.execute("""INSERT INTO books(id,path,directory,filename,filesize,filemtime,scanned_at,metadata_version,added_at,title,sort_title,language,series,series_index,format,active,last_read_at,percent_finished,reading_status)
VALUES(77,?,?,?,?,?,1000,2,900,'Legacy title','legacy title','ru','Legacy series',9,'FB2',1,1234567,.42,'reading')""",(str(root/"alpha.fb2"),str(root),"alpha.fb2",stat.st_size,int(stat.st_mtime)))
conn.execute("INSERT INTO authors(id,name,sort_name) VALUES(5,'Иван Петров','иван петров')")
conn.execute("INSERT INTO book_authors(book_id,author_id,ordinal) VALUES(77,5,1)")
conn.execute("INSERT INTO collections(id,name,sort_order) VALUES(8,'libraryx:favorite:to_read',10)")
conn.execute("INSERT INTO book_collections(book_id,collection_id) VALUES(77,8)")
conn.execute("PRAGMA user_version=4")
conn.commit();conn.close()
