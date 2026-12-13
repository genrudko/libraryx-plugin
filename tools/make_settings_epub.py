from pathlib import Path
from zipfile import ZipFile, ZIP_STORED, ZIP_DEFLATED
import sys
p=Path(sys.argv[1]);p.parent.mkdir(parents=True,exist_ok=True)
container='''<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>'''
opf='''<?xml version="1.0" encoding="UTF-8"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="uid">readerx-settings-epub</dc:identifier><dc:title>ReaderX EPUB test</dc:title><dc:language>ru</dc:language><meta property="dcterms:modified">2026-01-01T00:00:00Z</meta></metadata><manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/><item id="chapter" href="chapter.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="chapter"/></spine></package>'''
nav='''<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Contents</title></head><body><nav epub:type="toc"><ol><li><a href="chapter.xhtml">Chapter</a></li></ol></nav></body></html>'''
chapter='''<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Chapter</title></head><body><h1>Глава 1</h1><blockquote epub:type="epigraph"><p>Эпиграф для проверки.</p></blockquote>'''+("<p>Тестовая страница для проверки настройки оформления ReaderX. Проверяем изменение шрифта, интервалов и границ.</p>"*200)+"</body></html>"
with ZipFile(p,"w",ZIP_DEFLATED) as z:
 z.writestr("mimetype","application/epub+zip",compress_type=ZIP_STORED)
 for name,content in {"META-INF/container.xml":container,"OEBPS/content.opf":opf,"OEBPS/nav.xhtml":nav,"OEBPS/chapter.xhtml":chapter}.items():z.writestr(name,content)
