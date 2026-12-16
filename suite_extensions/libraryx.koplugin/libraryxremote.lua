-- LibraryX remote book records live in the regular catalog, but their
-- identity/version and managed cache lifetime are independent of file existence.
local M={MAX_BOOKS=20000,MAX_DIRS=2000,DEFAULT_QUOTA=512*1024*1024}
local H=require("libraryxremotehttp")
local lfs=require("libs/libkoreader-lfs")
local ffi=require("ffi")
require("ffi/posix_h")
local bit=require("bit")
local sha=require("ffi/sha2")
local json=require("json")
local function mode(p)return lfs.symlinkattributes(p,"mode")end
local function root()return require("datastorage"):getFullDataDir().."/.libraryx-remote"end
M.root=root
local function mkdir(p)
 if p=="/" or p==""then return end
 if mode(p)then assert(mode(p)=="directory","unsafe cache directory");return end
 mkdir(assert(p:match("^(.*)/[^/]+$")));assert(lfs.mkdir(p))
end
local function guard(p)
 while p~="/" and p~="" do assert(mode(p)~="link","unsafe cache path");p=assert(p:match("^(.*)/[^/]+$"))end
end
local function text(x,n)
 if type(x)=="string" and #x<=n and not x:gsub("\n",""):find("[%z%c]")then return x end
end
local function rows(repo,sql,...)
 local stmt=repo.storage:open():prepare(sql);stmt:reset():bind(...)
 local result={};while true do local r=stmt:step();if not r then break end;result[#result+1]=r end;stmt:close();return result
end
local function run(repo,sql,...)
 local s=repo.storage:open():prepare(sql);s:reset():bind(...):step();s:close()
end
function M.schema(db)
 db:exec([[CREATE TABLE IF NOT EXISTS lx_remote_sources(
  id TEXT PRIMARY KEY,name TEXT NOT NULL,url TEXT NOT NULL,user TEXT NOT NULL,updated INTEGER,enabled INTEGER NOT NULL DEFAULT 1);
 CREATE TABLE IF NOT EXISTS lx_remote_books(
  path TEXT PRIMARY KEY REFERENCES books(path) ON UPDATE CASCADE ON DELETE CASCADE,
  source TEXT NOT NULL REFERENCES lx_remote_sources(id),object TEXT NOT NULL,revision TEXT NOT NULL,
  bytes INTEGER NOT NULL,expected_sha TEXT,download_sha TEXT,listing_revision TEXT,pinned INTEGER NOT NULL DEFAULT 0,
  available INTEGER NOT NULL DEFAULT 1,cache_rel TEXT NOT NULL UNIQUE);
 CREATE INDEX IF NOT EXISTS idx_lx_remote_source ON lx_remote_books(source,available);]])
 local function column(tab,col,decl)
  local q=db:prepare("PRAGMA table_info("..tab..");");local found=false
  while true do local r=q:step();if not r then break end;if r[2]==col then found=true end end;q:close()
  if not found then db:exec("ALTER TABLE "..tab.." ADD COLUMN "..col.." "..decl..";")end
 end
 column("lx_remote_sources","enabled","INTEGER NOT NULL DEFAULT 1")
 column("lx_remote_books","listing_revision","TEXT")
end
-- Portable archives preserve relative identity; a different device may use
-- a different KOReader data directory. Never resolve an arbitrary DB path.
local function safeRel(rel)
 if type(rel)~="string" then return false end
 local a,b,ext=rel:match("^(%x+)/(%x+)/book%.([a-z0-9.]+)$")
 return a and #a==32 and #b==64 and ext and not ext:find("..",1,true)
end
function M.rebase(db)
 local prefix=root().."/";local s=db:prepare("SELECT path,cache_rel FROM lx_remote_books WHERE substr(path,1,?)<>?;");s:reset():bind(#prefix,prefix);local changes={}
 while true do local r=s:step();if not r then break end
  if safeRel(r[2]) and r[1]~=root().."/"..r[2]then changes[#changes+1]={r[1],root().."/"..r[2]}end
 end;s:close()
 if #changes==0 then return end
 db:exec("BEGIN IMMEDIATE;")
 local ok,err=pcall(function()
  local q=db:prepare("UPDATE books SET path=?,directory=? WHERE path=?;")
  for _,c in ipairs(changes)do q:reset():bind(c[2],root().."/"..c[2]:sub(#root()+2,#root()+33),c[1]):step()end;q:close()
 end)
 if ok then db:exec("COMMIT;")else db:exec("ROLLBACK;");error(err)end
end
function M.managed(path)
 return type(path)=="string" and path:sub(1,#root()+1)==root().."/" and not not safeRel(path:sub(#root()+2))
end
function M.sources(repo)
 local out={}
 for _,r in ipairs(rows(repo,"SELECT id,name,url,user,updated,enabled FROM lx_remote_sources ORDER BY name,id;"))do
  out[#out+1]={id=r[1],name=r[2],url=r[3],user=r[4],updated=tonumber(r[5]),enabled=tonumber(r[6])==1}
 end;return out
end
function M.source(repo,id)
 local r=rows(repo,"SELECT id,name,url,user,updated,enabled FROM lx_remote_sources WHERE id=?;",id)[1]
 if r then return {id=r[1],name=r[2],url=r[3],user=r[4],updated=tonumber(r[5]),enabled=tonumber(r[6])==1}end
end
local session={}
local function authPath(id)
 assert(type(id)=="string" and #id==32 and id:match("^%x+$"),"invalid storage ID")
 return require("datastorage"):getFullDataDir().."/.libraryx-remote-auth/"..id
end
function M.password(source)
 if session[source.id]~=nil then return session[source.id]end
 local p=authPath(source.id);guard(p)
 if mode(p)~="file"then return nil end
 local f=assert(io.open(p,"rb"));local s=f:read(2049)or "";f:close()
 assert(#s<=2048 and not s:find("[%z\r\n]"),"invalid local credentials");return s
end
function M.setPassword(source,pwd,remember)
 assert(type(pwd)=="string" and #pwd<=2048 and not pwd:find("[%z\r\n]"),"invalid password")
 local p=authPath(source.id);guard(p)
 if remember then
  mkdir(assert(p:match("^(.*)/[^/]+$")))
  assert(not mode(p) or mode(p)=="file","unsafe credential file")
  local tmp=p..".part";assert(not mode(tmp),"incomplete credential file")
  local fd=ffi.C.open(tmp,bit.bor(ffi.C.O_WRONLY,ffi.C.O_CREAT,ffi.os=="OSX" and 2048 or 128),ffi.cast("unsigned int",384))
  assert(fd>=0,"cannot create credential file")
  local ok,n=pcall(ffi.C.write,fd,pwd,#pwd);local synced=ffi.C.fsync(fd);local closed=ffi.C.close(fd)
  if not ok or tonumber(n)~=#pwd or synced~=0 or closed~=0 or not os.rename(tmp,p)then os.remove(tmp);error("credential save failed")end
 elseif mode(p) then assert(mode(p)=="file" and os.remove(p),"cannot forget password")end
 session[source.id]=pwd
end
function M.forgetPassword(source)
 local p=authPath(source.id);guard(p)
 if mode(p)then assert(mode(p)=="file" and os.remove(p),"cannot forget password")end
 session[source.id]=nil
end
function M.addSource(repo,name,url,user,pwd,remember)
 assert(text(name,192) and name~="" and not name:find("\n",1,true),"storage name required")
 local c=H.config(url,user)
 local id=sha.sha256(c.url.."\0"..c.user):sub(1,32)
 local s={id=id,name=name,url=c.url,user=c.user,enabled=true}
 M.setPassword(s,pwd,remember)
 run(repo,[[INSERT INTO lx_remote_sources(id,name,url,user) VALUES(?,?,?,?)
 ON CONFLICT(id) DO UPDATE SET name=excluded.name,enabled=1;]],id,name,c.url,c.user)
 return s
end
local function extension(name)
 local n=name:lower()
 if n:match("%.fb2%.zip$")then return "fb2.zip"end
 local ext=n:match("%.([a-z0-9]+)$")
 local formats={fb2=true,fbz=true,fb3=true,epub=true,epub3=true,mobi=true,azw=true,azw3=true,pdf=true,djvu=true,txt=true,rtf=true,docx=true,pdb=true,prc=true,cbz=true,cbr=true}
 if formats[ext]then return ext end
end
M.extension=extension
function M.scan(source,password)
 local c=H.config(source.url,source.user);local todo={""};local i=1;local seen={[""]=true};local out={}
 while i<=#todo do
  for _,e in ipairs(H.list(c,password,todo[i]))do
   if e.folder then
    assert(not seen[e.object] and #todo<M.MAX_DIRS,"folder limit or loop")
    seen[e.object]=true;todo[#todo+1]=e.object
   elseif extension(e.name) and e.size and e.size>0 and e.size<=H.MAX_FILE then
    assert(#out<M.MAX_BOOKS,"catalog size limit")
    out[#out+1]=e
   end
  end
  i=i+1
 end
 return out
end
local function validSHA(s)return type(s)=="string" and #s==64 and s:match("^%x+$") and s:lower() or nil end
function M.fromManifest(source,manifest)
 assert(type(manifest)=="table" and manifest.schema==1 and type(manifest.collections)=="table","invalid library manifest")
 local c=H.config(source.url,source.user);local found
 for _,x in ipairs(manifest.collections)do
  if x.url==c.url then found=x;break end
 end
 assert(found and type(found.books)=="table" and #found.books<=M.MAX_BOOKS,"catalog does not match storage URL")
 local result={}
 for _,e in ipairs(found.books)do
  assert(type(e)=="table");local obj=H.relative(e.object);local name=obj:match("([^/]+)$")
  local size=tonumber(e.size);local expected=validSHA(e.sha256)
  if extension(name) and size and size>0 and size<=H.MAX_FILE then
   assert(expected,"indexed manifest requires SHA-256")
   result[#result+1]={object=obj,name=name,size=size,expected_sha=expected,modified=text(e.modified,128),
    title=text(e.title,4096),authors=text(e.authors,4096),series=text(e.series,4096),series_index=tonumber(e.number),
    metadata=text(e.metadata,32)}
  end
 end
 return result
end
function M.apply(repo,source,entries)
 local configured=M.source(repo,source.id)
 assert(configured and configured.enabled,"storage disabled or unknown")
 assert(type(entries)=="table" and #entries<=M.MAX_BOOKS,"catalog limit")
 local now=os.time();local seen={}
 repo:beginScanBatch()
 local ok,err=pcall(function()
  run(repo,"UPDATE lx_remote_books SET available=0 WHERE source=?;",source.id)
  for _,e in ipairs(entries)do
   local obj=H.relative(e.object);local name=obj:match("([^/]+)$")
   local ext=assert(extension(name));local size=assert(tonumber(e.size))
   assert(size%1==0 and size>0 and size<=H.MAX_FILE and not seen[obj],"invalid or duplicate book");seen[obj]=true
   local expected=validSHA(e.expected_sha)
   local listing=not expected and sha.sha256(tostring(e.etag or "").."\0"..tostring(e.modified or "").."\0"..size) or nil
   local rev=expected or listing
   local previous=rows(repo,[[SELECT r.path,r.revision,r.expected_sha,r.download_sha,r.listing_revision,b.last_read_at,b.percent_finished
     FROM lx_remote_books r JOIN books b ON b.path=r.path WHERE r.source=? AND r.object=? AND r.bytes=?;]],source.id,obj,size)
   local path
   for _,p in ipairs(previous)do
    if p[2]==rev or (expected and (p[3]==expected or p[4]==expected)) or (listing and p[5]==listing) then path=p[1];break end
   end
   if not path then
    for _,p in ipairs(previous)do
     -- Bind a manifest to a previously undownloaded filename entry;
     -- never attach old reading data to unverified different bytes.
     if expected and not p[3] and not p[4] and not p[6] and not p[7] and mode(p[1])~="file"
        or listing and p[3] and not p[5] then path=p[1];break end
    end
   end
   local rel=source.id.."/"..sha.sha256(obj.."\0"..rev).."/book."..ext
   path=path or root().."/"..rel
   local existing=rows(repo,"SELECT id FROM books WHERE path=?;",path)[1]
   if not existing then
    local book=require("model").bookRecord(path,{size=size},{
     title=e.title or name:gsub("%.[^%.]+$",""):gsub("%.fb2$",""),authors=e.authors,series=e.series,series_index=e.series_index
    },{metadata_version=3,status="new"},now)
    book.filename=name;book.format=ext:upper();book.directory=root().."/"..source.id
    book.rich={source=e.metadata=="fb2" and "remote-verified" or "remote-filename"}
    repo:upsertBook(book)
    run(repo,[[INSERT INTO lx_remote_books(path,source,object,revision,bytes,expected_sha,cache_rel)
      VALUES(?,?,?,?,?,?,?);]],path,source.id,obj,rev,size,expected,rel)
   else
    run(repo,"UPDATE books SET active=1 WHERE path=?;",path)
    if expected then
     local prior=rows(repo,"SELECT source FROM book_metadata WHERE book_id=?;",existing[1])[1]
     if prior and prior[1]=="remote-filename" then
      local book=require("model").bookRecord(path,{size=size},{title=e.title or name,authors=e.authors,series=e.series,series_index=e.series_index},{metadata_version=3,status="new"},now)
      book.filename=name;book.format=ext:upper();book.directory=root().."/"..source.id;book.rich={source=e.metadata=="fb2" and "remote-verified" or "remote-filename"}
      repo:upsertBook(book)
     end
    end
   end
   run(repo,"UPDATE lx_remote_books SET available=1,expected_sha=COALESCE(?,expected_sha),listing_revision=COALESCE(?,listing_revision) WHERE path=?;",expected,listing,path)
  end
  -- Retain old editions only when they have reading history, favorites,
  -- a pinned copy or actual local bytes. Unread removed items disappear.
  for _,old in ipairs(rows(repo,[[SELECT r.path,b.last_read_at,b.percent_finished,b.reading_status,r.pinned,
    EXISTS(SELECT 1 FROM book_collections bc WHERE bc.book_id=b.id)
    FROM lx_remote_books r JOIN books b ON b.path=r.path WHERE r.source=? AND r.available=0;]],source.id))do
   local keep=old[2]~=nil or (tonumber(old[3])or 0)>0 or old[4]=="complete" or tonumber(old[5])==1 or tonumber(old[6])==1
     or (M.managed(old[1]) and mode(old[1])=="file")
   run(repo,"UPDATE books SET active=? WHERE path=?;",keep and 1 or 0,old[1])
  end
  run(repo,"UPDATE lx_remote_sources SET updated=? WHERE id=?;",now,source.id)
 end)
 repo:endScanBatch(ok)
 if not ok then error(err)end
 return #entries
end
function M.lookup(repo,path)
 if not M.managed(path)then return nil end
 local r=rows(repo,[[SELECT source,object,revision,bytes,expected_sha,download_sha,pinned,available,cache_rel
 FROM lx_remote_books WHERE path=?;]],path)[1]
 if r and safeRel(r[9]) and root().."/"..r[9]==path then
  return {path=path,source=r[1],object=r[2],revision=r[3],size=tonumber(r[4]),sha=r[5],download_sha=r[6],pinned=tonumber(r[7])==1,available=tonumber(r[8])==1}
 end
end
function M.book(repo,path)
 local r=rows(repo,"SELECT id FROM books WHERE path=? AND active=1;",path)[1]
 return r and repo:getBookDetails(tonumber(r[1]))
end
function M.restoreDisplay(repo,e)
 local source=assert(M.source(repo,e.source))
 run(repo,"UPDATE books SET filename=?,directory=? WHERE path=?;",e.object:match("([^/]+)$"),root().."/"..source.id,e.path)
end
function M.cacheUsage(repo)
 local n,count=0,0
 for _,r in ipairs(rows(repo,"SELECT path FROM lx_remote_books;"))do
  if M.managed(r[1]) and mode(r[1])=="file"then n=n+(lfs.attributes(r[1],"size")or 0);count=count+1 end
 end
 return n,count
end
function M.quota()
 local n=tonumber(G_reader_settings:readSetting("libraryx_remote_quota",M.DEFAULT_QUOTA))
 return n and math.max(64*1024*1024,math.min(8*1024*1024*1024,n)) or M.DEFAULT_QUOTA
end
function M.prepare(repo,entry)
 assert(entry.available,"book no longer in remote catalog")
 assert(M.managed(entry.path),"unsafe managed path")
 guard(entry.path);mkdir(entry.path:match("^(.*)/[^/]+$"))
 assert(not mode(entry.path),"local copy already exists")
 local used=M.cacheUsage(repo)
 assert(used+entry.size<=M.quota(),"cache limit: remove local copies or increase quota")
 local _,free=require("ffi/util").df(root())
 assert(free and free>entry.size+32*1024*1024,"not enough free space")
 local tmp=entry.path..".part";if mode(tmp) then assert(mode(tmp)=="file" and os.remove(tmp),"unsafe unfinished local download")end
 return tmp
end
function M.download(source,password,entry,tmp)
 assert(tmp==entry.path..".part" and M.managed(entry.path),"unsafe cache target")
 guard(tmp);assert(not mode(tmp),"download already exists")
 local f=assert(io.open(tmp,"wb"));local hash=sha.sha256();local n=0
 local ok,err=pcall(function()
  H.request(H.config(source.url,source.user),password,"GET",entry.object,false,nil,function(b,e)
   if b then n=n+#b;assert(n<=entry.size,"remote book size changed");assert(f:write(b));hash(b)end;return 1
  end,entry.size)
  assert(n==entry.size,"incomplete remote book")
 end)
 local closed=f:close()
 if not ok or not closed then os.remove(tmp);error(err or "download close failed")end
 local digest=hash()
 if (entry.sha and digest~=entry.sha) or (entry.download_sha and digest~=entry.download_sha)then os.remove(tmp);error("remote edition changed: refresh catalog")end
 return digest
end
function M.finish(repo,entry,tmp,digest)
 assert(validSHA(digest) and M.managed(entry.path) and tmp==entry.path..".part")
 guard(entry.path);assert(not mode(entry.path) and mode(tmp)=="file" and lfs.attributes(tmp,"size")==entry.size,"download stage invalid")
 local fd=ffi.C.open(tmp,ffi.C.O_RDONLY);assert(fd>=0,"cannot sync download")
 local synced=ffi.C.fsync(fd);ffi.C.close(fd);assert(synced==0,"cannot sync download")
 run(repo,"UPDATE lx_remote_books SET download_sha=? WHERE path=?;",digest,entry.path)
 assert(os.rename(tmp,entry.path),"cannot publish local book")
 return entry.path
end
function M.pin(repo,entry,value)
 assert(M.lookup(repo,entry.path));run(repo,"UPDATE lx_remote_books SET pinned=? WHERE path=?;",value and 1 or 0,entry.path)
end
function M.removeLocal(repo,path,active)
 local e=assert(M.lookup(repo,path),"not a managed book")
 assert(not e.pinned,"book is pinned");assert(path~=active,"book still open");assert(e.available,"remote original no longer confirmed; keeping local copy")
 guard(path);assert(mode(path)=="file","no local copy")
 local b=M.book(repo,path)
 if b and ((b.percent_finished or 0)>0 or b.reading_status=="complete" or b.last_read_at)then
  assert(require("docsettings"):findSidecarFile(path),"reading metadata not saved; keeping file")
 end
 assert(os.remove(path),"cannot delete local copy")
 -- Never call FileManager delete: that purges history and sidecars.
 return true
end
function M.toggleSource(repo,source,enabled)
 if not enabled then
  M.apply(repo,source,{})
 end
 run(repo,"UPDATE lx_remote_sources SET enabled=? WHERE id=?;",enabled and 1 or 0,source.id)
end
return M
