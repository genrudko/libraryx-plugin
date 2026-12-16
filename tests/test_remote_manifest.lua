local base=assert(os.getenv("RX_TEST_DIR"))
local old=assert(os.getenv("RX_OLD_LX"))
local new=assert(os.getenv("RX_TEST_ROOT"))
local original_path=package.path
G_reader_settings=require("luasettings"):open(base.."/settings.reader.lua")
package.path=old.."/libraryx.koplugin/?.lua;"..original_path
local Repo=require("libraryrepo");local repo=Repo.new()
local localbook=base.."/local.fb2"
local record=require("model").bookRecord(localbook,{size=42,modification=1},{title="Existing local book",authors="QA"},{metadata_version=3,status="reading",percent_finished=.4,last_read_at=123},1)
repo:upsertBook(record)
local initial=repo:listCatalogBooks()[1];assert(initial and initial.title=="Existing local book")
repo:setFavorite(initial.id,"to_read",true)
assert(tonumber(repo.storage:open():rowexec("PRAGMA user_version;"))==5)
repo.storage:close()
package.loaded.libraryrepo=nil;package.loaded.storage=nil
package.path=new.."/libraryx.koplugin/?.lua;"..new.."/readerx.koplugin/?.lua;"..original_path
Repo=require("libraryrepo");repo=Repo.new()
local R=require("libraryxremote");local lfs=require("libs/libkoreader-lfs")
assert(tonumber(repo.storage:open():rowexec("PRAGMA user_version;"))==6)
assert(repo:getBookDetails(initial.id).percent_finished==.4 and repo:hasFavorite(initial.id,"to_read"))
print("PASS actual v5 to v6 migration preserves local book ID, progress and favorites")
local f=assert(io.open(assert(os.getenv("RX_MANIFEST")),"rb"));local manifest=require("json").decode(f:read("*a"));f:close()
local total,rich=0,0
local source,first
for i,c in ipairs(manifest.collections)do
 local s=R.addSource(repo,"QA manifest "..i,c.url,"qa","synthetic-only",false)
 assert(s.enabled)
 local entries=R.fromManifest(s,manifest)
 assert(#entries==#c.books)
 total=total+#entries
 for _,e in ipairs(entries)do if e.metadata=="fb2" then rich=rich+1 end end
 assert(R.apply(repo,s,entries)==#entries)
 source=s;first=entries[1]
end
assert(repo:countBooks()==total+1 and R.cacheUsage(repo)==0)
assert(total>=5000 and rich>=5000)
local remote_count=0
for _,b in ipairs(repo:listCatalogBooks())do if R.managed(b.path)then
 remote_count=remote_count+1;assert(not lfs.attributes(b.path))
end end
assert(remote_count==total)
print("PASS actual private VigilaNTe snapshot imported",total,"books;",rich,"verified FB2; no book files downloaded")
-- Generic file listing and the SHA-256 manifest refer to the same entry;
-- refreshing a matching listing does not duplicate its catalog identity.
local oldrow
for _,b in ipairs(repo:listCatalogBooks())do local e=R.lookup(repo,b.path);if e and e.source==source.id and e.object==first.object then oldrow=b;break end end
assert(oldrow)
local one={object=first.object,name=first.name,size=first.size,etag='"synthetic-same-revision"',modified="same"}
R.apply(repo,source,{one})
assert(R.lookup(repo,oldrow.path).available and R.book(repo,oldrow.path).id==oldrow.id)
R.apply(repo,source,{first})
assert(R.lookup(repo,oldrow.path).available)
R.toggleSource(repo,source,false);assert(not R.source(repo,source.id).enabled)
assert(not pcall(R.apply,repo,source,{first}))
R.toggleSource(repo,source,true);assert(R.source(repo,source.id).enabled)
assert(R.apply(repo,source,{first})==1)
print("PASS manifest/list refresh identity; disable and re-enable source; no duplicate available version")
repo.storage:close()
