-- Exercise real LibraryX list rows, long holds, popup and category choices.
return function(r,base,library_only)
    local UI=require("ui/uimanager")
    local L=require("libraryxi18n").t
    local G=require("libraryxlayout")
    local S=require("libraryxsettings")
    local F=require("libraryxfavorites")
    local Repo=require("libraryrepo")
    local Storage=require("storage")
    local Model=require("model")
    local lx=library_only and r or assert(r.ui.libraryx)
    local log=assert(io.open(base.."/favorites-ui.log","w"))
    local n=0
    local function pass(msg)n=n+1;log:write("PASS "..msg.."\n");log:flush()end
    local function top()return UI:getTopmostVisibleWidget()end
    local function stop(err)
        log:write(err and "FAIL "..tostring(err).."\n" or "PASS TOTAL "..n.."\n")
        log:close();UI:quit(err and 1 or 0)
    end
    local function tap(v,rect,hold)
        assert(v:dispatch({pos={x=rect.x+math.floor(rect.w/2),y=rect.y+math.floor(rect.h/2)}},hold))
        UI:forceRePaint()
    end
    local function slot(v,i,hold)
        assert(i and i>=1,"missing slot")
        v:onGotoPage(math.ceil(i/v.g.capacity))
        tap(v,G.item(v.g,i-v.first+1),hold)
    end
    local function find(v,fn)
        for i,row in ipairs(v.item_table or {})do if fn(row)then return i,row end end
        error("missing row in "..tostring(v.title))
    end
    local function popupChoice(p,label)
        local k=0
        for _,row in ipairs(p.rows or {}) do
            if not row.disabled then k=k+1 end
            if row.text==label then assert(not row.disabled);tap(p,p.hits[k].r);return end
        end
        error("missing popup "..label)
    end
    local function toggle(v,label,wanted)
        local i,row=find(v,function(x)return x.text==label end)
        assert(row.checked~=nil)
        if row.checked~=wanted then slot(v,i)end
        local _,nextrow=find(v,function(x)return x.text==label end)
        assert(nextrow.checked==wanted,"category state incorrect")
    end
    local function shot(name)
        UI:setDirty("all","ui");UI:forceRePaint();require("device").screen:shot(base.."/reports/"..name..".png")
    end
    UI:scheduleIn(1,function()
        local ok,err=xpcall(function()
            for i=1,10 do if top()==lx.ui then break end;UI:close(top())end
            local repo=Repo.new(Storage.new(base.."/qa-favorites.sqlite3"))
            local ui=require("libraryui").new(lx,repo);lx.library_ui=ui
            S.set("first_letter_threshold",512);S.set("catalog_filters",{});S.set("view_mode","simple")
            S.set("category_names",{to_read="QA custom"})
            G_reader_settings:saveSetting("libraryx_library_root",base.."/Books")
            local folder=base.."/Books/QA"
            local function add(name,title,author,series,number)
                repo:upsertBook(Model.bookRecord(folder.."/"..name..".fb2",{size=42,modification=1},{title=title,authors=author,series=series,series_index=number},{metadata_version=3},1))
            end
            add("one","QA One","QA Author","Shared",1)
            add("two","QA Two","QA Other","Shared",1)
            local book=repo:listCatalogBooks()[1]
            repo:setFavorite(book.id,"to_read",true)
            ui:showRoot()
            local function root()ui:returnToRoot();UI:forceRePaint()end
            ui:showAuthors()
            local v=top()
            slot(v,find(v,function(x)return x.text=="QA Author"end),true)
            popupChoice(top(),L("favorites"))
            local choice=top();toggle(choice,"QA custom",true);toggle(choice,L("favorite_later"),true)
            shot("author-categories")
            UI:close(choice)
            assert(F.memberships(repo,"author","QA Author","").to_read)
            pass("author long hold opens existing renamed-category picker, supports multiple memberships")
            root();ui:showSeries();v=top()
            slot(v,find(v,function(x)return x.text=="Shared"end),true);popupChoice(top(),L("favorites"));toggle(top(),"QA custom",true);UI:close(top())
            assert(F.memberships(repo,"series","Shared","").to_read)
            root();ui:showAuthors();v=top()
            slot(v,(find(v,function(x)return x.text=="QA Author"end)))
            v=top();slot(v,(find(v,function(x)return x.text==L("expand_series")end)))
            v=top();slot(v,find(v,function(x)return x.text=="Shared"end),true);popupChoice(top(),L("favorites"))
            toggle(top(),L("favorite_worthy"),true);UI:close(top())
            assert(F.memberships(repo,"author_series","Shared","QA Author").worthy)
            pass("global series and author-scoped series added independently by long hold")
            root();ui:showFolder(base.."/Books");v=top()
            slot(v,find(v,function(x)return x.text=="QA"end),true)
            local p=top();assert(#p.rows==3)
            popupChoice(p,L("favorites"));toggle(top(),"QA custom",true);UI:close(top())
            assert(F.memberships(repo,"folder",folder,"").to_read)
            assert(not S.get("folder_bookmarks")[folder])
            pass("folder favorites coexist with original bookmark and scan actions")
            root();ui:showFavorites("to_read");v=top()
            assert(#v.item_table==4)
            shot("mixed-favorites")
            local function entity(kind,key)
                return find(v,function(x)return x.libraryx_favorite_entity and x.libraryx_favorite_entity.kind==kind and x.libraryx_favorite_entity.key==key end)
            end
            slot(v,(entity("author","QA Author")))
            local destination=top();assert(destination.nav_route.kind=="author" and #destination.libraryx_source_books==1)
            UI:close(destination);v=top()
            add("three","QA Three","QA Author","Shared",2);ui:refreshRoot()
            slot(v,(entity("series","Shared")))
            destination=top();assert(destination.nav_route.kind=="series_books" and #destination.libraryx_source_books==3)
            UI:close(destination);v=top()
            slot(v,(entity("folder",folder)))
            destination=top();assert(destination.nav_route.kind=="folder" and #destination.libraryx_source_books==3)
            UI:close(destination);v=top()
            pass("mixed favorites preserve marked book and open live author/series/folder catalogs including new books")
            -- Search by entity type, open without leaking the shortcut search into the destination.
            v:applySearch(L("favorite_author"))
            assert(#v.item_table==1);slot(v,1)
            destination=top();assert(#destination.libraryx_source_books==2)
            UI:close(destination);v=top();v:applySearch("")
            pass("favorite search finds shortcuts without filtering out destination books")
            slot(v,entity("author","QA Author"),true);popupChoice(top(),L("favorites"))
            toggle(top(),"QA custom",false);UI:close(top())
            assert(#v.item_table==3 and F.memberships(repo,"author","QA Author","").later and repo:hasFavorite(book.id,"to_read"))
            pass("removal refreshes current category immediately without removing other categories or marked books")
            root();ui:showFavorites();v=top()
            assert(#v.item_table==5)
            slot(v,(entity("author_series","Shared")))
            destination=top();assert(destination.nav_route.kind=="author_series" and #destination.libraryx_source_books==2)
            UI:close(destination)
            root();ui:showFavorites("worthy");assert(#top().item_table==1)
            pass("All view deduplicates memberships; scoped series opens only the selected author's books")
            repo.storage:close()
        end,debug.traceback)
        stop(not ok and err or nil)
    end)
end
