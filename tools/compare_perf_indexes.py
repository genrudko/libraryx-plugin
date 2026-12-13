"""Compare complete effective and raw metadata across two test SQLite catalogs."""
import sqlite3,sys
def extract(path):
    db=sqlite3.connect(path)
    sqls={
    'book': 'select filename,title,sort_title,language,series,series_index,description,format,reading_status from books order by filename',
    'metadata': 'select b.filename,m.source,m.extraction_error,m.date,m.publication_year,m.publisher,m.isbn,m.identifier,m.version,m.signature,m.author_search from book_metadata m join books b on b.id=m.book_id order by b.filename',
    'series': 'select b.filename,s.ordinal,s.name,s.path,s.parent,s.number,s.number_text,s.visible from book_series s join books b on b.id=s.book_id order by b.filename,s.ordinal',
    'authors': 'select b.filename,a.name,ba.ordinal from book_authors ba join books b on b.id=ba.book_id join authors a on a.id=ba.author_id order by b.filename,ba.ordinal',
    'genres': 'select b.filename,g.name from book_genres bg join books b on b.id=bg.book_id join genres g on g.id=bg.genre_id order by b.filename,g.name',
    'author_metadata': 'select b.filename,a.ordinal,a.name,a.first,a.middle,a.last,a.nickname,a.file_as from book_author_metadata a join books b on b.id=a.book_id order by b.filename,a.ordinal'}
    assert db.execute('pragma integrity_check').fetchone()[0]=='ok'
    assert not db.execute('pragma foreign_key_check').fetchall()
    result={k:db.execute(sql).fetchall() for k,sql in sqls.items()}
    db.close()
    return result
a,z=map(extract,sys.argv[1:3])
for k in a:
    print(k,len(a[k]),len(z[k]),'MATCH' if a[k]==z[k] else 'DIFFERENT')
    assert a[k]==z[k],k
print('PASS: identical effective/raw metadata; both SQLite integrity and foreign-key checks')
