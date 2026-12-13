local Storage = require("storage")
local Metadata=require("libraryxmetadata")

local LibraryRepo = {}
LibraryRepo.__index = LibraryRepo

function LibraryRepo.new(storage)
    return setmetatable({
        storage = storage or Storage.new(),
    }, LibraryRepo)
end

local function step_done(stmt, ...)
    stmt:reset():bind(...):step()
end


local function collect_rows(stmt, map)
    local out = {}
    while true do
        local row = stmt:step()
        if not row then break end
        out[#out + 1] = map(row)
    end
    return out
end


function LibraryRepo:hydrateMetadata(books,full)
    local db=self.storage:open()
    local byid={}
    for _,b in ipairs(books) do byid[b.id]=b;b.series_list={} end
    for i=1,#books,400 do
        local ids={}
        for j=i,math.min(i+399,#books) do ids[#ids+1]=tostring(assert(tonumber(books[j].id))) end
        local where=" WHERE book_id IN ("..table.concat(ids,",")..")"
        local stmt=db:prepare("SELECT book_id,source,extraction_error,date,publication_year,publisher,isbn,identifier,version,author_search,             (SELECT COALESCE(NULLIF(am.file_as,''),a.name)              FROM book_authors ba JOIN authors a ON a.id=ba.author_id              LEFT JOIN book_author_metadata am ON am.book_id=ba.book_id AND am.name=a.name              WHERE ba.book_id=book_metadata.book_id ORDER BY ba.ordinal,am.ordinal LIMIT 1)             FROM book_metadata"..where)
        while true do
            local r=stmt:step();if not r then break end
            local b=byid[tonumber(r[1])]
            b.metadata_source=r[2];b.metadata_error=r[3];b.date=r[4];b.publication_year=r[5];b.publisher=r[6];b.isbn=r[7];b.identifier=r[8];b.version=r[9];b.author_search=r[10];b.author_sort=r[11]
        end
        stmt=db:prepare("SELECT book_id,name,path,parent,number,number_text,visible FROM book_series"..where.." ORDER BY book_id,ordinal")
        while true do
            local r=stmt:step();if not r then break end
            local b=byid[tonumber(r[1])]
            local v={name=r[2],path=r[3],parent=r[4],number=tonumber(r[5]),number_text=r[6]}
            if tonumber(r[7])==1 then b.series_list[#b.series_list+1]=v
            elseif full then b.original_series=b.original_series or {};b.original_series[#b.original_series+1]=v end
        end
        if full then
            stmt=db:prepare("SELECT book_id,name,first,middle,last,nickname,file_as FROM book_author_metadata"..where.." ORDER BY book_id,ordinal")
            while true do
                local r=stmt:step();if not r then break end
                local b=byid[tonumber(r[1])]
                b.author_metadata=b.author_metadata or {}
                b.author_metadata[#b.author_metadata+1]={name=r[2],first=r[3],middle=r[4],last=r[5],nickname=r[6],file_as=r[7]}
            end
        end
    end
    return books
end

-- Only the scanner owns a batch. Close it before finishScan or any other
-- writer. Each individual book is isolated by its own savepoint.
function LibraryRepo:beginScanBatch()
    assert(not self.scan_batch)
    self.storage:open():exec("BEGIN IMMEDIATE;")
    self.scan_batch=true
    self.batch_statements={}
    self.batch_count=0
end
function LibraryRepo:scanStatement(sql)
    if not self.scan_batch then return self.storage:open():prepare(sql) end
    local stmt=self.batch_statements[sql]
    if not stmt then stmt=self.storage:open():prepare(sql);self.batch_statements[sql]=stmt end
    return stmt
end
function LibraryRepo:endScanBatch(commit)
    if not self.scan_batch then return end
    local db=self.storage:open()
    for _,stmt in pairs(self.batch_statements) do stmt:close() end
    self.batch_statements=nil
    self.scan_batch=nil
    self.batch_count=nil
    local ok,err=pcall(db.exec,db,commit and "COMMIT;" or "ROLLBACK;")
    if not ok then pcall(db.exec,db,"ROLLBACK;");error(err) end
end

function LibraryRepo:upsertBook(book)
    local db = self.storage:open()
    db:exec(self.scan_batch and "SAVEPOINT lx_book;" or "BEGIN IMMEDIATE;")
    local ok, err = pcall(function()
        local stmt = self:scanStatement([[
            INSERT INTO books (
                path, directory, filename, filesize, filemtime, scanned_at, scan_token,
                metadata_version, added_at, title, sort_title, language, series, series_index, description,
                format, active, last_read_at, percent_finished, reading_status
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(path) DO UPDATE SET
                directory=excluded.directory,
                filename=excluded.filename,
                filesize=excluded.filesize,
                filemtime=excluded.filemtime,
                scanned_at=excluded.scanned_at,
                scan_token=excluded.scan_token,
                metadata_version=excluded.metadata_version,
                title=excluded.title,
                sort_title=excluded.sort_title,
                language=excluded.language,
                series=excluded.series,
                series_index=excluded.series_index,
                description=excluded.description,
                format=excluded.format,
                active=1,
                last_read_at=COALESCE(excluded.last_read_at,books.last_read_at),
                percent_finished=COALESCE(excluded.percent_finished,books.percent_finished),
                reading_status=CASE WHEN excluded.percent_finished IS NULL AND excluded.reading_status='new' THEN COALESCE(books.reading_status,excluded.reading_status) ELSE excluded.reading_status END;
        ]])
        step_done(stmt,
            book.path, book.directory, book.filename, book.filesize, book.filemtime,
            book.scanned_at, book.scan_token, book.metadata_version, book.added_at,
            book.title, book.sort_title, book.language,
            book.series, book.series_index, book.description, book.format, book.active,
            book.last_read_at, book.percent_finished, book.reading_status)

        local id_stmt = self:scanStatement("SELECT id FROM books WHERE path = ?;")
        local id_row = id_stmt:reset():bind(book.path):step()
        assert(id_row and id_row[1], "book row missing after upsert")
        local book_id = id_row[1]

        local rich=book.rich or {}
        local search={}
        for _,a in ipairs(rich.authors or {}) do
            for _,k in ipairs{"name","first","middle","last","nickname","file_as"} do
                if a[k] and a[k]~="" then search[#search+1]=a[k] end
            end
        end
        step_done(self:scanStatement([[INSERT OR REPLACE INTO book_metadata
            (book_id,source,extraction_error,date,publication_year,publisher,isbn,identifier,version,signature,author_search)
            VALUES (?,?,?,?,?,?,?,?,?,?,?);]]),book_id,rich.source or "native",book.extraction_error,
            rich.date,rich.publication_year,rich.publisher,rich.isbn,rich.identifier,rich.version,book.metadata_signature,
            table.concat(search,"\n"))
        step_done(self:scanStatement("DELETE FROM book_series WHERE book_id=?;"),book_id)
        local series_stmt=self:scanStatement([[INSERT INTO book_series(book_id,ordinal,name,path,parent,number,number_text,visible)
            VALUES (?,?,?,?,?,?,?,?);]])
        local ss=book.series_list
        if not ss or #ss==0 then ss=Metadata.series(book) end
        for i,v in ipairs(ss) do
            step_done(series_stmt,book_id,i,v.name,v.path,v.parent,v.number,v.number_text,v.visible==false and 0 or 1)
        end
        step_done(self:scanStatement("DELETE FROM book_author_metadata WHERE book_id=?;"),book_id)
        local author_meta=self:scanStatement([[INSERT INTO book_author_metadata(book_id,ordinal,name,first,middle,last,nickname,file_as)
            VALUES (?,?,?,?,?,?,?,?);]])
        for i,v in ipairs(rich.authors or {}) do
            step_done(author_meta,book_id,i,v.name,v.first,v.middle,v.last,v.nickname,v.file_as)
        end

        step_done(self:scanStatement("DELETE FROM book_authors WHERE book_id = ?;"), book_id)
        local insert_author = self:scanStatement([[
            INSERT INTO authors(name, sort_name) VALUES (?, ?)
            ON CONFLICT(name) DO NOTHING;
        ]])
        local author_id_stmt = self:scanStatement("SELECT id FROM authors WHERE name = ?;")
        local link_author = self:scanStatement([[
            INSERT OR REPLACE INTO book_authors(book_id, author_id, ordinal)
            VALUES (?, ?, ?);
        ]])
        for ordinal, name in ipairs(book.authors or {}) do
            step_done(insert_author, name, name:lower())
            local row = author_id_stmt:reset():bind(name):step()
            assert(row and row[1], "author id missing")
            step_done(link_author, book_id, row[1], ordinal)
        end

        step_done(self:scanStatement("DELETE FROM book_genres WHERE book_id = ?;"), book_id)
        local insert_genre = self:scanStatement([[
            INSERT INTO genres(name, sort_name) VALUES (?, ?)
            ON CONFLICT(name) DO NOTHING;
        ]])
        local genre_id_stmt = self:scanStatement("SELECT id FROM genres WHERE name = ?;")
        local link_genre = self:scanStatement([[
            INSERT OR REPLACE INTO book_genres(book_id, genre_id)
            VALUES (?, ?);
        ]])
        for _, name in ipairs(book.genres or {}) do
            step_done(insert_genre, name, name:lower())
            local row = genre_id_stmt:reset():bind(name):step()
            assert(row and row[1], "genre id missing")
            step_done(link_genre, book_id, row[1])
        end
    end)
    if ok then
        db:exec(self.scan_batch and "RELEASE lx_book;" or "COMMIT;")
    else
        pcall(function() db:exec(self.scan_batch and "ROLLBACK TO lx_book; RELEASE lx_book;" or "ROLLBACK;") end)
        error(err)
    end
end


function LibraryRepo:startScan(root_path, started_at)
    local db = self.storage:open()
    db:exec("BEGIN IMMEDIATE;")
    local ok, token_or_err = pcall(function()
        local current = tonumber(db:rowexec(
            "SELECT value FROM meta WHERE key='scan_generation';")) or 0
        local token = current + 1
        local gen_stmt = db:prepare([[
            INSERT INTO meta(key, value) VALUES ('scan_generation', ?)
            ON CONFLICT(key) DO UPDATE SET value=excluded.value;
        ]])
        step_done(gen_stmt, tostring(token))
        local root_stmt = db:prepare([[
            INSERT INTO scan_roots(path, enabled, last_scan_at)
            VALUES (?, 1, ?)
            ON CONFLICT(path) DO UPDATE SET enabled=1, last_scan_at=excluded.last_scan_at;
        ]])
        step_done(root_stmt, root_path, started_at)
        return token
    end)
    if ok then
        db:exec("COMMIT;")
        return token_or_err
    end
    pcall(function() db:exec("ROLLBACK;") end)
    error(token_or_err)
end

function LibraryRepo:touchUnchanged(path, attrs, scan_token, scanned_at, read_state)
    local db = self.storage:open()
    local stmt = self:scanStatement([[
        UPDATE books
        SET filesize=?, filemtime=?, scan_token=?, active=1,
            last_read_at=COALESCE(?,last_read_at), percent_finished=COALESCE(?,percent_finished), reading_status=CASE WHEN ?='new' AND last_read_at IS NOT NULL THEN COALESCE(reading_status,'new') ELSE ? END
        WHERE path=?;
    ]])
    step_done(stmt,
        tonumber(attrs.size) or 0,
        tonumber(attrs.modification) or 0,
        scan_token,
        read_state.last_read_at,
        read_state.percent_finished,
        read_state.status,
        read_state.status,
        path)
end

function LibraryRepo:finishScan(root_path, scan_token, finished_at)
    local db = self.storage:open()
    local prefix = root_path
    if prefix:sub(-1) ~= "/" then prefix = prefix .. "/" end
    db:exec("BEGIN IMMEDIATE;")
    local ok, err = pcall(function()
        local deactivate = db:prepare([[
            UPDATE books
            SET active=0
            WHERE active=1
              AND substr(path, 1, ?) = ?
              AND (scan_token IS NULL OR scan_token <> ?);
        ]])
        step_done(deactivate, #prefix, prefix, scan_token)
        local root_stmt = db:prepare([[
            UPDATE scan_roots SET last_scan_at=? WHERE path=?;
        ]])
        step_done(root_stmt, finished_at, root_path)
    end)
    if ok then
        db:exec("COMMIT;")
    else
        pcall(function() db:exec("ROLLBACK;") end)
        error(err)
    end
end

function LibraryRepo:getFingerprint(path)
    local db = self.storage:open()
    local stmt = db:prepare([[
        SELECT filesize, filemtime, metadata_version,(SELECT signature FROM book_metadata m WHERE m.book_id=books.id)
        FROM books WHERE path = ? AND active = 1;
    ]])
    local row = stmt:reset():bind(path):step()
    if not row then return nil end
    return {
        filesize = tonumber(row[1]),
        filemtime = tonumber(row[2]),
        metadata_version = tonumber(row[3]) or 0,signature=row[4],
    }
end

function LibraryRepo:getFingerprintMap(root_path)
    local db = self.storage:open()
    local prefix = root_path
    if prefix:sub(-1) ~= "/" then prefix = prefix .. "/" end
    local stmt = db:prepare([[
        SELECT path, filesize, filemtime, metadata_version,(SELECT signature FROM book_metadata m WHERE m.book_id=books.id)
        FROM books
        WHERE active=1 AND substr(path, 1, ?) = ?;
    ]])
    stmt:reset():bind(#prefix, prefix)
    local map = {}
    while true do
        local row = stmt:step()
        if not row then break end
        map[row[1]] = {
            filesize = tonumber(row[2]),
            filemtime = tonumber(row[3]),
            metadata_version = tonumber(row[4]) or 0,signature=row[5],
        }
    end
    return map
end

function LibraryRepo:adoptExistingRealMetadata(version)
    if version>=3 then return end -- v3 requires actual rich extraction
    local db = self.storage:open()
    local stmt = db:prepare([[
        UPDATE books
        SET metadata_version=?
        WHERE metadata_version < ?
          AND (
              (series IS NOT NULL AND series <> '')
              OR (language IS NOT NULL AND language <> '')
              OR (description IS NOT NULL AND description <> '')
              OR EXISTS (
                  SELECT 1 FROM book_authors ba WHERE ba.book_id=books.id
              )
              OR EXISTS (
                  SELECT 1 FROM book_genres bg WHERE bg.book_id=books.id
              )
          );
    ]])
    step_done(stmt, version, version)
end

function LibraryRepo:pendingMetadataCount(version)
    local stmt=self.storage:open():prepare("SELECT count(*) FROM books WHERE active=1 AND metadata_version<?;")
    local row=stmt:reset():bind(version):step()
    return row and tonumber(row[1]) or 0
end

function LibraryRepo:catalogCounts()
    local db=self.storage:open()
    local stmt=db:prepare([[SELECT
        (SELECT count(*) FROM books WHERE active=1),
        (SELECT count(DISTINCT ba.author_id) FROM book_authors ba JOIN books b ON b.id=ba.book_id WHERE b.active=1),
        (SELECT EXISTS(SELECT 1 FROM books b WHERE b.active=1 AND NOT EXISTS(SELECT 1 FROM book_authors ba WHERE ba.book_id=b.id))),
        (SELECT count(DISTINCT path) FROM (
            SELECT bs.path AS path FROM book_series bs JOIN books b ON b.id=bs.book_id WHERE b.active=1 AND bs.visible=1
            UNION ALL SELECT b.series FROM books b WHERE b.active=1 AND b.series IS NOT NULL AND b.series<>'' AND NOT EXISTS(SELECT 1 FROM book_series bs WHERE bs.book_id=b.id AND bs.visible=1))),
        (SELECT count(DISTINCT title) FROM books WHERE active=1 AND title IS NOT NULL AND title<>'')
    ;]])
    local row=stmt:step();stmt:close()
    return {books=tonumber(row[1]),authors=tonumber(row[2])+tonumber(row[3]),series=tonumber(row[4]),titles=tonumber(row[5])}
end

function LibraryRepo:catalogSummary()
    local db=self.storage:open()
    local out={books=self:countBooks(),authors={},series={},titles={},folders={},unknown_authors=0}
    out.unknown_authors=tonumber(db:rowexec([[SELECT count(*) FROM books b
        WHERE b.active=1 AND NOT EXISTS(SELECT 1 FROM book_authors ba WHERE ba.book_id=b.id);]])) or 0
    local queries={
        authors=[[SELECT a.name,count(DISTINCT b.id) FROM authors a JOIN book_authors ba ON ba.author_id=a.id JOIN books b ON b.id=ba.book_id WHERE b.active=1 GROUP BY a.name;]],
        series=[[SELECT path,count(DISTINCT id) FROM (
            SELECT bs.path AS path,b.id AS id FROM book_series bs JOIN books b ON b.id=bs.book_id WHERE b.active=1 AND bs.visible=1
            UNION ALL SELECT b.series,b.id FROM books b WHERE b.active=1 AND b.series IS NOT NULL AND b.series<>'' AND NOT EXISTS(SELECT 1 FROM book_series bs WHERE bs.book_id=b.id AND bs.visible=1)
        ) GROUP BY path;]],
        titles=[[SELECT title,count(*) FROM books WHERE active=1 AND title IS NOT NULL AND title<>'' GROUP BY title;]],
        folders=[[SELECT directory,count(*) FROM books WHERE active=1 GROUP BY directory;]],
    }
    for key,sql in pairs(queries) do
        local stmt=db:prepare(sql)
        while true do local row=stmt:step();if not row then break end;out[key][row[1]]=tonumber(row[2]) end
        stmt:close()
    end
    return out
end

function LibraryRepo:countBooks()
    local db = self.storage:open()
    return tonumber(db:rowexec("SELECT count(*) FROM books WHERE active = 1;")) or 0
end

function LibraryRepo:listBooks(limit, offset)
    local db = self.storage:open()
    local stmt = db:prepare([[
        SELECT id, path, title, series, series_index, language, format,
               filesize, last_read_at, percent_finished, reading_status
        FROM books
        WHERE active = 1
        ORDER BY sort_title, title
        LIMIT ? OFFSET ?;
    ]])
    stmt:reset():bind(limit or 50, offset or 0)
    return self:hydrateMetadata(collect_rows(stmt, function(row)
        return {
            id = tonumber(row[1]), path = row[2], title = row[3], series = row[4],
            series_index = tonumber(row[5]), language = row[6], format = row[7],
            filesize = tonumber(row[8]), last_read_at = tonumber(row[9]),
            percent_finished = tonumber(row[10]), reading_status = row[11],
        }
    end))
end


function LibraryRepo:countAuthors()
    local db = self.storage:open()
    return tonumber(db:rowexec([[
        SELECT count(DISTINCT a.id)
        FROM authors a
        JOIN book_authors ba ON ba.author_id=a.id
        JOIN books b ON b.id=ba.book_id
        WHERE b.active=1;
    ]])) or 0
end

function LibraryRepo:countSeries()
    local db = self.storage:open()
    return tonumber(db:rowexec([[
        SELECT count(DISTINCT bs.path) FROM book_series bs JOIN books b ON b.id=bs.book_id WHERE b.active=1 AND bs.visible=1;
    ]])) or 0
end

function LibraryRepo:listAuthors()
    local db = self.storage:open()
    local stmt = db:prepare([[
        SELECT a.id, a.name, count(DISTINCT b.id),COALESCE(MIN(NULLIF(am.file_as,'')),a.name)
        FROM authors a
        JOIN book_authors ba ON ba.author_id=a.id
        JOIN books b ON b.id=ba.book_id
        LEFT JOIN book_author_metadata am ON am.book_id=b.id AND am.name=a.name
        WHERE b.active=1
        GROUP BY a.id, a.name
        ORDER BY 4,a.name;
    ]])
    return collect_rows(stmt, function(row)
        return { id=tonumber(row[1]), name=row[2], count=tonumber(row[3]) or 0,sort_name=row[4] }
    end)
end

function LibraryRepo:listSeries()
    local db = self.storage:open()
    local stmt = db:prepare([[
        SELECT bs.path,count(DISTINCT b.id) FROM book_series bs JOIN books b ON b.id=bs.book_id WHERE b.active=1 AND bs.visible=1 GROUP BY bs.path ORDER BY lower(bs.path),bs.path;
    ]])
    return collect_rows(stmt, function(row)
        return { name=row[1], count=tonumber(row[2]) or 0 }
    end)
end

function LibraryRepo:listFolders()
    local db = self.storage:open()
    local stmt = db:prepare([[
        SELECT directory, count(*)
        FROM books
        WHERE active=1
        GROUP BY directory
        ORDER BY lower(directory), directory;
    ]])
    return collect_rows(stmt, function(row)
        return { name=row[1], count=tonumber(row[2]) or 0 }
    end)
end

function LibraryRepo:listBooksByAuthor(author_id)
    local db = self.storage:open()
    local stmt = db:prepare([[
        SELECT
            b.id, b.path, b.title, b.series, b.series_index, b.language,
            b.format, b.filesize, b.last_read_at, b.percent_finished,
            b.reading_status, b.filemtime, b.added_at,
            COALESCE((
                SELECT group_concat(x.name, char(10))
                FROM (
                    SELECT a.name AS name
                    FROM book_authors ba2
                    JOIN authors a ON a.id=ba2.author_id
                    WHERE ba2.book_id=b.id
                    ORDER BY ba2.ordinal
                ) x
            ), '') AS authors,
            COALESCE((
                SELECT group_concat(y.name, char(10))
                FROM (
                    SELECT g.name AS name
                    FROM book_genres bg2
                    JOIN genres g ON g.id=bg2.genre_id
                    WHERE bg2.book_id=b.id
                    ORDER BY g.name
                ) y
            ), '') AS genres, b.scanned_at
        FROM books b
        JOIN book_authors ba ON ba.book_id=b.id
        WHERE b.active=1 AND ba.author_id=?
        ORDER BY CASE WHEN b.series IS NULL OR b.series='' THEN 1 ELSE 0 END,
                 lower(b.series), b.series_index, b.sort_title, b.title;
    ]])
    stmt:reset():bind(author_id)
    return self:hydrateMetadata(collect_rows(stmt, function(row)
        return {
            id=tonumber(row[1]), path=row[2], title=row[3], series=row[4],
            series_index=tonumber(row[5]), language=row[6], format=row[7],
            filesize=tonumber(row[8]), last_read_at=tonumber(row[9]),
            percent_finished=tonumber(row[10]), reading_status=row[11],
            filemtime=tonumber(row[12]), added_at=tonumber(row[13]),
            authors=row[14] or "", genres=row[15] or "", scanned_at=tonumber(row[16]),
        }
    end))
end

function LibraryRepo:listBooksBySeries(series)
    local db = self.storage:open()

    -- Keep this path intentionally simple. It is hit directly from a Menu
    -- callback on Kindle, so avoid nested aggregate subqueries here.
    local stmt = db:prepare([[
        SELECT
            id, path, title, ? AS selected_series, COALESCE((SELECT number FROM book_series bs WHERE bs.book_id=books.id AND bs.path=? AND visible=1 ORDER BY ordinal LIMIT 1),CASE WHEN series=? THEN series_index END) AS selected_number, language,
            format, filesize, last_read_at, percent_finished,
            reading_status, filemtime, added_at, scanned_at
        FROM books
        WHERE active=1 AND (EXISTS (SELECT 1 FROM book_series bs WHERE bs.book_id=books.id AND bs.path=? AND visible=1) OR series=?)
        ORDER BY CASE WHEN selected_number IS NULL THEN 1 ELSE 0 END,selected_number,sort_title,title;
    ]])
    stmt:reset():bind(series,series,series,series,series)

    local books = collect_rows(stmt, function(row)
        return {
            id=tonumber(row[1]), path=row[2], title=row[3], series=row[4],
            series_index=tonumber(row[5]), language=row[6], format=row[7],
            filesize=tonumber(row[8]), last_read_at=tonumber(row[9]),
            percent_finished=tonumber(row[10]), reading_status=row[11],
            filemtime=tonumber(row[12]), added_at=tonumber(row[13]),
            authors="", genres="", scanned_at=tonumber(row[14]),
        }
    end)

    local author_stmt = db:prepare([[
        SELECT a.name
        FROM book_authors ba
        JOIN authors a ON a.id=ba.author_id
        WHERE ba.book_id=?
        ORDER BY ba.ordinal, a.name;
    ]])
    local genre_stmt = db:prepare([[
        SELECT g.name
        FROM book_genres bg
        JOIN genres g ON g.id=bg.genre_id
        WHERE bg.book_id=?
        ORDER BY g.name;
    ]])

    for _, book in ipairs(books) do
        local authors = {}
        author_stmt:reset():bind(book.id)
        while true do
            local row = author_stmt:step()
            if not row then break end
            authors[#authors + 1] = row[1]
        end
        book.authors = table.concat(authors, "\n")

        local genres = {}
        genre_stmt:reset():bind(book.id)
        while true do
            local row = genre_stmt:step()
            if not row then break end
            genres[#genres + 1] = row[1]
        end
        book.genres = table.concat(genres, "\n")
    end

    return self:hydrateMetadata(books)
end

function LibraryRepo:listBooksByFolder(folder)
    local db = self.storage:open()
    local stmt = db:prepare([[
        SELECT
            b.id, b.path, b.title, b.series, b.series_index, b.language,
            b.format, b.filesize, b.last_read_at, b.percent_finished,
            b.reading_status, b.filemtime, b.added_at,
            COALESCE((
                SELECT group_concat(x.name, char(10))
                FROM (
                    SELECT a.name AS name
                    FROM book_authors ba2
                    JOIN authors a ON a.id=ba2.author_id
                    WHERE ba2.book_id=b.id
                    ORDER BY ba2.ordinal
                ) x
            ), '') AS authors,
            COALESCE((
                SELECT group_concat(y.name, char(10))
                FROM (
                    SELECT g.name AS name
                    FROM book_genres bg2
                    JOIN genres g ON g.id=bg2.genre_id
                    WHERE bg2.book_id=b.id
                    ORDER BY g.name
                ) y
            ), '') AS genres, b.scanned_at
        FROM books b
        WHERE b.active=1 AND b.directory=?
        ORDER BY b.sort_title, b.title;
    ]])
    stmt:reset():bind(folder)
    return self:hydrateMetadata(collect_rows(stmt, function(row)
        return {
            id=tonumber(row[1]), path=row[2], title=row[3], series=row[4],
            series_index=tonumber(row[5]), language=row[6], format=row[7],
            filesize=tonumber(row[8]), last_read_at=tonumber(row[9]),
            percent_finished=tonumber(row[10]), reading_status=row[11],
            filemtime=tonumber(row[12]), added_at=tonumber(row[13]),
            authors=row[14] or "", genres=row[15] or "", scanned_at=tonumber(row[16]),
        }
    end))
end

function LibraryRepo:listRecent(limit)
    local db = self.storage:open()
    local stmt = db:prepare([[
        SELECT
            b.id, b.path, b.title, b.series, b.series_index, b.language,
            b.format, b.filesize, b.last_read_at, b.percent_finished,
            b.reading_status, b.filemtime, b.added_at,
            COALESCE((
                SELECT group_concat(x.name, char(10))
                FROM (
                    SELECT a.name AS name
                    FROM book_authors ba2
                    JOIN authors a ON a.id=ba2.author_id
                    WHERE ba2.book_id=b.id
                    ORDER BY ba2.ordinal
                ) x
            ), '') AS authors,
            COALESCE((
                SELECT group_concat(y.name, char(10))
                FROM (
                    SELECT g.name AS name
                    FROM book_genres bg2
                    JOIN genres g ON g.id=bg2.genre_id
                    WHERE bg2.book_id=b.id
                    ORDER BY g.name
                ) y
            ), '') AS genres, b.scanned_at
        FROM books b
        WHERE b.active=1 AND b.last_read_at IS NOT NULL
        ORDER BY b.last_read_at DESC
        LIMIT ?;
    ]])
    stmt:reset():bind(limit or 100)
    return self:hydrateMetadata(collect_rows(stmt, function(row)
        return {
            id=tonumber(row[1]), path=row[2], title=row[3], series=row[4],
            series_index=tonumber(row[5]), language=row[6], format=row[7],
            filesize=tonumber(row[8]), last_read_at=tonumber(row[9]),
            percent_finished=tonumber(row[10]), reading_status=row[11],
            filemtime=tonumber(row[12]), added_at=tonumber(row[13]),
            authors=row[14] or "", genres=row[15] or "", scanned_at=tonumber(row[16]),
        }
    end))
end

function LibraryRepo:getMetadataVersion()
    local db = self.storage:open()
    return tonumber(db:rowexec(
        "SELECT value FROM meta WHERE key='metadata_version';")) or 0
end

function LibraryRepo:setMetadataVersion(version)
    local db = self.storage:open()
    local stmt = db:prepare([[
        INSERT INTO meta(key, value) VALUES ('metadata_version', ?)
        ON CONFLICT(key) DO UPDATE SET value=excluded.value;
    ]])
    step_done(stmt, tostring(version))
end

function LibraryRepo:getBookDetails(book_id)
    local db = self.storage:open()
    local stmt = db:prepare([[
        SELECT
            b.id, b.path, b.directory, b.title, b.series, b.series_index,
            b.language, b.description, b.format, b.filesize,
            b.last_read_at, b.percent_finished, b.reading_status,
            b.filemtime, b.added_at,
            COALESCE((
                SELECT group_concat(x.name, char(10))
                FROM (
                    SELECT a.name AS name
                    FROM book_authors ba
                    JOIN authors a ON a.id=ba.author_id
                    WHERE ba.book_id=b.id
                    ORDER BY ba.ordinal
                ) x
            ), '') AS authors,
            COALESCE((
                SELECT group_concat(y.name, char(10))
                FROM (
                    SELECT g.name AS name
                    FROM book_genres bg
                    JOIN genres g ON g.id=bg.genre_id
                    WHERE bg.book_id=b.id
                    ORDER BY g.name
                ) y
            ), '') AS genres, b.scanned_at
        FROM books b
        WHERE b.id=? AND b.active=1
        LIMIT 1;
    ]])
    stmt:reset():bind(book_id)
    local row = stmt:step()
    if not row then return nil end
    local book={
        id=tonumber(row[1]), path=row[2], directory=row[3], title=row[4],
        series=row[5], series_index=tonumber(row[6]), language=row[7],
        description=row[8], format=row[9], filesize=tonumber(row[10]),
        last_read_at=tonumber(row[11]), percent_finished=tonumber(row[12]),
        reading_status=row[13], filemtime=tonumber(row[14]),
        added_at=tonumber(row[15]), authors=row[16] or "", genres=row[17] or "", scanned_at=tonumber(row[18]),
    }
    return self:hydrateMetadata({book},true)[1]
end


function LibraryRepo:listCatalogBooks(limit, offset)
    local db = self.storage:open()
    local stmt = db:prepare([[
        SELECT
            b.id, b.path, b.title, b.series, b.series_index, b.language,
            b.format, b.filesize, b.last_read_at, b.percent_finished,
            b.reading_status, b.filemtime, b.added_at,
            COALESCE((
                SELECT group_concat(x.name, char(10))
                FROM (
                    SELECT a.name AS name
                    FROM book_authors ba2
                    JOIN authors a ON a.id=ba2.author_id
                    WHERE ba2.book_id=b.id
                    ORDER BY ba2.ordinal
                ) x
            ), '') AS authors,
            COALESCE((
                SELECT group_concat(y.name, char(10))
                FROM (
                    SELECT g.name AS name
                    FROM book_genres bg2
                    JOIN genres g ON g.id=bg2.genre_id
                    WHERE bg2.book_id=b.id
                    ORDER BY g.name
                ) y
            ), '') AS genres, b.scanned_at
        FROM books b
        WHERE b.active=1
        ORDER BY b.id
        LIMIT ? OFFSET ?;
    ]])
    stmt:reset():bind(limit or -1, offset or 0)
    return self:hydrateMetadata(collect_rows(stmt, function(row)
        return {
            id=tonumber(row[1]), path=row[2], title=row[3], series=row[4],
            series_index=tonumber(row[5]), language=row[6], format=row[7],
            filesize=tonumber(row[8]), last_read_at=tonumber(row[9]),
            percent_finished=tonumber(row[10]), reading_status=row[11],
            filemtime=tonumber(row[12]), added_at=tonumber(row[13]),
            authors=row[14] or "", genres=row[15] or "", scanned_at=tonumber(row[16]),
        }
    end))
end


local FAVORITE_COLLECTIONS = {
    { slug="to_read", label="favorite_to_read", order=10 },
    { slug="read", label="favorite_read", order=20 },
    { slug="later", label="favorite_later", order=30 },
    { slug="worthy", label="favorite_worthy", order=40 },
    { slug="trash", label="favorite_trash", order=50 },
    { slug="unknown", label="favorite_unknown", order=60 },
}

local function favoriteCollectionName(slug)
    for _, spec in ipairs(FAVORITE_COLLECTIONS) do
        if spec.slug == slug then return "libraryx:favorite:" .. slug end
    end
end

function LibraryRepo:ensureFavoriteCollections()
    local db=self.storage:open()
    local stmt=db:prepare("INSERT OR IGNORE INTO collections(name,sort_order) VALUES (?,?);")
    for _,spec in ipairs(FAVORITE_COLLECTIONS) do
        step_done(stmt,"libraryx:favorite:"..spec.slug,spec.order)
    end
end

function LibraryRepo:listFavoriteCollections()
    self:ensureFavoriteCollections()
    local out={}
    for _,spec in ipairs(FAVORITE_COLLECTIONS) do
        out[#out+1]={slug=spec.slug,label=spec.label,order=spec.order}
    end
    return out
end

function LibraryRepo:hasFavorite(book_id,slug)
    local name=assert(favoriteCollectionName(slug),"unknown favorite tag")
    local db=self.storage:open()
    local stmt=db:prepare([[
        SELECT 1 FROM book_collections bc
        JOIN collections c ON c.id=bc.collection_id
        WHERE bc.book_id=? AND c.name=? LIMIT 1;
    ]])
    return stmt:reset():bind(book_id,name):step() ~= nil
end

function LibraryRepo:setFavorite(book_id,slug,enabled)
    local name=assert(favoriteCollectionName(slug),"unknown favorite tag")
    self:ensureFavoriteCollections()
    local db=self.storage:open()
    if enabled then
        local stmt=db:prepare("SELECT id FROM collections WHERE name=? LIMIT 1;")
        local row=stmt:reset():bind(name):step()
        assert(row and row[1],"favorite collection missing")
        step_done(db:prepare([[
            INSERT OR IGNORE INTO book_collections(book_id,collection_id) VALUES (?,?);
        ]]),book_id,row[1])
    else
        step_done(db:prepare([[
            DELETE FROM book_collections
            WHERE book_id=? AND collection_id=(SELECT id FROM collections WHERE name=? LIMIT 1);
        ]]),book_id,name)
    end
end


function LibraryRepo:listFavoriteBooks(slug)
    local name=slug and assert(favoriteCollectionName(slug),"unknown favorite tag") or nil
    self:ensureFavoriteCollections()
    local db=self.storage:open()
    local where=name and [[
        b.active=1 AND EXISTS (
            SELECT 1 FROM book_collections bc
            JOIN collections c ON c.id=bc.collection_id
            WHERE bc.book_id=b.id AND c.name=?
        )
    ]] or [[
        b.active=1 AND EXISTS (
            SELECT 1 FROM book_collections bc
            JOIN collections c ON c.id=bc.collection_id
            WHERE bc.book_id=b.id AND c.name LIKE 'libraryx:favorite:%'
        )
    ]]
    local stmt=db:prepare(([[SELECT
        b.id,b.path,b.title,b.series,b.series_index,b.language,
        b.format,b.filesize,b.last_read_at,b.percent_finished,
        b.reading_status,b.filemtime,b.added_at,
        COALESCE((SELECT group_concat(x.name,char(10)) FROM (
            SELECT a.name AS name FROM book_authors ba2
            JOIN authors a ON a.id=ba2.author_id
            WHERE ba2.book_id=b.id ORDER BY ba2.ordinal
        ) x),'') AS authors,
        COALESCE((SELECT group_concat(y.name,char(10)) FROM (
            SELECT g.name AS name FROM book_genres bg2
            JOIN genres g ON g.id=bg2.genre_id
            WHERE bg2.book_id=b.id ORDER BY g.name
        ) y),'') AS genres, b.scanned_at
        FROM books b WHERE ]]..where..[[
        ORDER BY b.sort_title,b.title,b.id;]]))
    if name then stmt:reset():bind(name) end
    return self:hydrateMetadata(collect_rows(stmt,function(row)
        return {
            id=tonumber(row[1]),path=row[2],title=row[3],series=row[4],
            series_index=tonumber(row[5]),language=row[6],format=row[7],
            filesize=tonumber(row[8]),last_read_at=tonumber(row[9]),
            percent_finished=tonumber(row[10]),reading_status=row[11],
            filemtime=tonumber(row[12]),added_at=tonumber(row[13]),
            authors=row[14] or "",genres=row[15] or "",scanned_at=tonumber(row[16]),
        }
    end))
end

function LibraryRepo:deleteBookByPath(path)
    local db=self.storage:open()
    step_done(db:prepare("DELETE FROM books WHERE path=?;"),path)
end

function LibraryRepo:clearIndex()
    local db=self.storage:open()
    db:exec("UPDATE books SET active=0, metadata_version=0;")
end
function LibraryRepo:updateReadingState(path,time,percent,status)
    local db=self.storage:open()
    step_done(db:prepare([[UPDATE books SET last_read_at=?,percent_finished=?,reading_status=? WHERE path=?;]]),time,percent,status,path)
end
return LibraryRepo
