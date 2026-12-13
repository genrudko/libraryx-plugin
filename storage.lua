local DataStorage = require("datastorage")
local Device = require("device")
local SQ3 = require("lua-ljsqlite3/init")

local Storage = {}
Storage.__index = Storage

local SCHEMA_VERSION = 5

local SCHEMA = [[
CREATE TABLE IF NOT EXISTS meta (
    key TEXT PRIMARY KEY,
    value TEXT
);

CREATE TABLE IF NOT EXISTS books (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    path TEXT NOT NULL UNIQUE,
    directory TEXT NOT NULL,
    filename TEXT NOT NULL,
    filesize INTEGER,
    filemtime INTEGER,
    scanned_at INTEGER NOT NULL,
    scan_token INTEGER,
    metadata_version INTEGER NOT NULL DEFAULT 0,
    added_at INTEGER,
    title TEXT,
    sort_title TEXT,
    language TEXT,
    series TEXT,
    series_index REAL,
    description TEXT,
    format TEXT,
    active INTEGER NOT NULL DEFAULT 1,
    last_read_at INTEGER,
    percent_finished REAL,
    reading_status TEXT
);

CREATE TABLE IF NOT EXISTS authors (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    sort_name TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS book_authors (
    book_id INTEGER NOT NULL,
    author_id INTEGER NOT NULL,
    ordinal INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY(book_id, author_id),
    FOREIGN KEY(book_id) REFERENCES books(id) ON DELETE CASCADE,
    FOREIGN KEY(author_id) REFERENCES authors(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS book_metadata (
    book_id INTEGER PRIMARY KEY REFERENCES books(id) ON DELETE CASCADE,
    source TEXT, extraction_error TEXT, date TEXT, publication_year TEXT,
    publisher TEXT, isbn TEXT, identifier TEXT, version TEXT, signature TEXT,
    author_search TEXT
);
CREATE TABLE IF NOT EXISTS book_series (
    book_id INTEGER NOT NULL REFERENCES books(id) ON DELETE CASCADE,
    ordinal INTEGER NOT NULL, name TEXT NOT NULL, path TEXT NOT NULL,
    parent TEXT, number REAL, number_text TEXT, visible INTEGER NOT NULL DEFAULT 1,
    PRIMARY KEY(book_id, ordinal)
);
CREATE INDEX IF NOT EXISTS idx_book_series_path ON book_series(path,visible,book_id);
CREATE TABLE IF NOT EXISTS book_author_metadata (
    book_id INTEGER NOT NULL REFERENCES books(id) ON DELETE CASCADE,
    ordinal INTEGER NOT NULL, name TEXT, first TEXT, middle TEXT, last TEXT,
    nickname TEXT, file_as TEXT,
    PRIMARY KEY(book_id,ordinal)
);
CREATE TABLE IF NOT EXISTS genres (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    sort_name TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS book_genres (
    book_id INTEGER NOT NULL,
    genre_id INTEGER NOT NULL,
    PRIMARY KEY(book_id, genre_id),
    FOREIGN KEY(book_id) REFERENCES books(id) ON DELETE CASCADE,
    FOREIGN KEY(genre_id) REFERENCES genres(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS collections (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    sort_order INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS book_collections (
    book_id INTEGER NOT NULL,
    collection_id INTEGER NOT NULL,
    PRIMARY KEY(book_id, collection_id),
    FOREIGN KEY(book_id) REFERENCES books(id) ON DELETE CASCADE,
    FOREIGN KEY(collection_id) REFERENCES collections(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS scan_roots (
    path TEXT PRIMARY KEY,
    enabled INTEGER NOT NULL DEFAULT 1,
    last_scan_at INTEGER
);

CREATE INDEX IF NOT EXISTS idx_books_active_title
    ON books(active, sort_title, title);
CREATE INDEX IF NOT EXISTS idx_books_series
    ON books(active, series, series_index, sort_title);
CREATE INDEX IF NOT EXISTS idx_books_last_read
    ON books(active, last_read_at DESC);
CREATE INDEX IF NOT EXISTS idx_books_language
    ON books(active, language);
CREATE INDEX IF NOT EXISTS idx_books_format
    ON books(active, format);
CREATE INDEX IF NOT EXISTS idx_books_scan_token
    ON books(scan_token, active);
CREATE INDEX IF NOT EXISTS idx_authors_sort
    ON authors(sort_name, name);
CREATE INDEX IF NOT EXISTS idx_book_authors_author
    ON book_authors(author_id, book_id);
CREATE INDEX IF NOT EXISTS idx_book_genres_genre
    ON book_genres(genre_id, book_id);
]]

local function ensureBooksMetadataVersion(db)
    local has_column = false
    local stmt = db:prepare("PRAGMA table_info(books);")
    while true do
        local row = stmt:step()
        if not row then break end
        if row[2] == "metadata_version" then
            has_column = true
            break
        end
    end
    if not has_column then
        db:exec("ALTER TABLE books ADD COLUMN metadata_version INTEGER NOT NULL DEFAULT 0;")
    end
end


local function ensureBooksAddedAt(db)
    local has_column = false
    local stmt = db:prepare("PRAGMA table_info(books);")
    while true do
        local row = stmt:step()
        if not row then break end
        if row[2] == "added_at" then
            has_column = true
            break
        end
    end
    if not has_column then
        db:exec("ALTER TABLE books ADD COLUMN added_at INTEGER;")
    end
    -- For an existing LibraryX database the best stable approximation is
    -- the last known scan timestamp. From this migration onward added_at
    -- is never changed by incremental scans.
    db:exec("UPDATE books SET added_at=scanned_at WHERE added_at IS NULL;")
end

function Storage.new(path)
    return setmetatable({
        path = path or (DataStorage:getSettingsDir() .. "/libraryx.sqlite3"),
        db = nil,
    }, Storage)
end

function Storage:open()
    if self.db then return self.db end
    self.db = SQ3.open(self.path)
    if Device:canUseWAL() then
        self.db:exec("PRAGMA journal_mode=WAL;")
    else
        self.db:exec("PRAGMA journal_mode=TRUNCATE;")
    end
    self.db:exec("PRAGMA foreign_keys=ON;")
    local version=tonumber(self.db:rowexec("PRAGMA user_version;")) or 0
    if version<SCHEMA_VERSION then
        self.db:exec(SCHEMA)
        ensureBooksMetadataVersion(self.db)
        ensureBooksAddedAt(self.db)
    end
    if version<5 then
        self.db:exec("BEGIN IMMEDIATE;")
        local ok,err=pcall(function()
            self.db:exec([[INSERT OR IGNORE INTO book_series(book_id,ordinal,name,path,number)
                SELECT id,1,series,series,series_index FROM books WHERE series IS NOT NULL AND series<>'';]])
            self.db:exec("PRAGMA user_version=5;")
        end)
        if ok then self.db:exec("COMMIT;") else self.db:exec("ROLLBACK;");error(err) end
    end
    return self.db
end

function Storage:close()
    if self.db then
        self.db:close()
        self.db = nil
    end
end

function Storage:selfTest()
    local db = self:open()
    db:exec("BEGIN IMMEDIATE;")
    db:exec("INSERT OR REPLACE INTO meta(key, value) VALUES ('m0_probe', 'ok');")
    local value = db:rowexec("SELECT value FROM meta WHERE key='m0_probe';")
    db:exec("DELETE FROM meta WHERE key='m0_probe';")
    db:exec("COMMIT;")
    assert(value == "ok", "LibraryX storage self-test failed")
    return true
end

return Storage
