-- Runs ONLY in an isolated SDL KOReader test runtime. Never packaged.
return function(ui,base)
    local UI=require("ui/uimanager")
    local Screen=require("device").screen
    local Settings=require("libraryxsettings")
    local Layout=require("libraryxlayout")
    local L=require("libraryxi18n").t
    local Lifecycle=require("libraryxlifecycle")
    local Reader=require("apps/reader/readerui")
    local Indexer=require("indexer")
    local lfs=require("libs/libkoreader-lfs")
    local log=assert(io.open(base.."/qa.log","w"))
    local n=0
    local function record(s) log:write(s.."\n");log:flush();print("LXQA "..s) end
    local function pass(s) n=n+1;record("PASS "..s) end
    local function top() return UI:getTopmostVisibleWidget() end
    local function snap(name)
        UI:forceRePaint()
        Screen:shot(base.."/reports/"..name..".png")
    end
    local function tap(view,r,hold)
        assert(view:dispatch({pos={x=r.x+math.floor(r.w/2),y=r.y+math.floor(r.h/2)}},hold==true))
    end
    local function slot(view,i)
        assert(i>=view.first and i<=view.last)
        tap(view,Layout.item(view.g,i-view.first+1))
    end
    local function popupChoice(p,text)
        for i,row in ipairs(p.rows) do
            if row.text==text then
                -- All enabled rows register one hit, but disabled rows do not.
                local h=0
                for j=1,i do if not p.rows[j].disabled then h=h+1 end end
                assert(not row.disabled)
                tap(p,p.hits[h].r);return
            end
        end
        error("popup row not found: "..text)
    end
    local function choice(view,text)
        for i,item in ipairs(view.item_table) do
            if item.text==text or item.text:find(text,1,true)==1 then
                view:onGotoPage(math.ceil(i/view.g.capacity));slot(view,i);return
            end
        end
        error("choice not found: "..text)
    end
    local root,list,read_path
    local steps={}
    local function nextStep(i)
        local deadline=require("ui/time").now()+require("ui/time").s(12)
        local function runStep()
            if i==2 and list and #list.covers>0 then
                local ready=true
                for _,c in ipairs(list.covers) do if not c.widget then ready=false;break end end
                if not ready and require("ui/time").now()<deadline then UI:scheduleIn(.1,runStep);return end
            end
            local ok,err=xpcall(steps[i],debug.traceback)
            if not ok then record("FAIL "..tostring(err));log:close();UI:quit(1);return end
            if i<#steps then nextStep(i+1) else record("PASS TOTAL "..n);log:close();UI:quit(0) end
        end
        UI:scheduleIn(.3,runStep)
    end
    steps[1]=function()
        Settings.set("first_letter_threshold",512);Settings.set("filter_list",true);Settings.set("tap_read",false);Settings.set("hide_duplicates",false);Settings.set("library_page_limit",250);Settings.set("tile_preference",false)
        Settings.set("catalog_filters",{})
        ui.filters={}
        ui:returnToRoot();ui:setRootSearch("")
        Settings.set("view_mode","metadata");Settings.set("list_density","auto")
        local idx=Indexer.new(ui.plugin.ui,ui.repo)
        for i=1,12 do
            local file=string.format("%s/Books/%02d.fb2",base,i)
            assert(idx:indexFile(file,nil,os.time()))
        end
        ui:refreshRoot()
        root=ui.plugin.library_menu
        assert(ui:rootSummary().books==12)
        assert(ui:rootSummary().authors["Илья Романов"] or require("libraryxfilters").countKeys(ui:rootSummary().authors)==2)
        assert(root.g.rows>=8)
        snap("01-root")
        pass("indexed 12 real FB2 and rendered root")
        slot(root,1);list=top()
        assert(list.kind=="books" and #list.item_table==12 and list.g.capacity==5, "list="..tostring(list.kind).." count="..tostring(list.item_table and #list.item_table).." cap="..tostring(list.g and list.g.capacity))
    end
    steps[2]=function()
        snap("02-metadata")
        assert(#list.covers==5)
        for _,c in ipairs(list.covers) do assert(c.widget,"missing rendered cover") end
        pass("five actual cover images and book metadata")
        list:onGotoPage(2);assert(list.first==6)
        list:onGotoPage(list.page_num);assert(list.last==12)
        list:applySearch("СЕВЕРНЫЙ ВЕТЕР 0");assert(#list.item_table==9)
        list.onSortTap();local p=top();snap("03-sort")
        popupChoice(p,L("sort_author"))
        assert(#list.item_table==9 and list.current_query=="СЕВЕРНЫЙ ВЕТЕР 0")
        local first=list.item_table[1].path
        list.onSortTap();popupChoice(top(),L("reverse_order"))
        assert(#list.item_table==9 and list.item_table[1].path~=first)
        pass("Cyrillic search, repeated sort, reverse and paging")
        list:applySearch("")
        list:showViewOptions();popupChoice(top(),L("view_tile"))
        assert(list.view_mode=="tile" and list.g.cols==3)
    end
    steps[3]=function()
        snap("04-tiles")
        list:showViewOptions();popupChoice(top(),L("show_metadata"))
        assert(list.view_mode=="simple" and #list.covers==0 and list.g.capacity==8)
        snap("05-simple")
        list:showViewOptions();popupChoice(top(),L("show_metadata"))
        assert(list.view_mode=="tile");list:setViewMode("metadata")
        list:hold(list.item_table[1]);local p=top();snap("06-context")
        popupChoice(p,L("favorites"))
        local favorites=top();assert(favorites.kind=="choice")
        local b=list.item_table[1].libraryx_book
        local first=ui.repo:listFavoriteCollections()[1]
        local before=ui.repo:hasFavorite(b.id,first.slug)
        slot(favorites,1)
        assert(ui.repo:hasFavorite(b.id,first.slug)~=before)
        snap("07-favorites")
        UI:close(favorites)
        pass("all three modes, contextual actions, persistent favorites")
        list:select(list.item_table[1]);local details=top()
        assert(details.book and details.book.path==b.path)
        read_path=b.path
        snap("08-book-info")
        assert(details.on_read)
        details.on_read()
    end
    steps[4]=function()
        assert(Reader.instance and Reader.instance.document,"reader did not open")
        assert(Reader.instance.document.file==read_path)
        snap("09-reading")
        pass("opened real book in CREngine from details")
        Reader.instance:onClose()
    end
    steps[5]=function()
        assert(not Reader.instance,"reader still open")
        assert(UI:isWidgetShown(list),"library list lost after closing reader")
        assert(not list.closed and #list.item_table==12)
        snap("10-reader-return")
        pass("reader closed and original list preserved")
        ui:returnToRoot();assert(UI:isWidgetShown(root))
        ui:showDataFilters();local f=top();snap("11-filters")
        choice(f,L("filter_language"));local values=top()
        choice(values,"EN")
        assert(ui.filters.language=="EN")
        assert(ui:rootSummary().books==4)
        snap("12-filter-values")
        UI:close(values);UI:close(f)
        ui:showAllBooks();local b=top();assert(#b.item_table==4)
        ui:returnToRoot()
        ui:clearFilters()
        assert(ui:rootSummary().books==12)
        pass("global filter selection changes root and all-books counts, clear restores")
        ui:showAuthors();local authors=top()
        assert(#authors.item_table==2)
        slot(authors,1);local series=top()
        assert(#series.item_table>=1)
        slot(series,1);local nested=top();slot(nested,1);local group=top()
        assert(group.kind=="books")
        assert(#group.item_table==4 or #group.item_table==8)
        pass("author-specific series grouping")
        ui:returnToRoot()
        ui:showTitles();local titles=top()
        assert(#titles.item_table==12)
        ui:returnToRoot()
        local settings=require("libraryxsettingsui").show(ui.plugin.ui and ui.plugin.ui.menu,ui.plugin)
        snap("13-settings")
        choice(settings,L("settings_book_list"));local sub=top()
        snap("14-settings-book-list")
        assert(sub.kind=="choice")
        choice(sub,L("list_density"));local density=top()
        choice(density,string.format(L("books_per_screen"),6))
        assert(Settings.get("list_density")==6)
        UI:close(density);UI:close(sub);UI:close(settings)
        Settings.set("list_density","auto")
        pass("custom settings tree, density persisted")
    end
    steps[6]=function()
        local db=ui.repo.storage:open()
        db:exec([[
            WITH RECURSIVE seq(n) AS (SELECT 1 UNION ALL SELECT n+1 FROM seq WHERE n<12005)
            INSERT INTO books(path,directory,filename,filesize,filemtime,scanned_at,added_at,title,sort_title,language,format,active)
            SELECT '/qa-synthetic/'||n||'.fb2','/qa-synthetic',n||'.fb2',10,1,1,1,
                printf('QA %05d',n),printf('qa %05d',n),'en','FB2',1 FROM seq;
        ]])
        local started=os.clock()
        ui:refreshRoot()
        assert(ui:rootSummary().books==12017)
        Settings.set("view_mode","simple")
        ui:showAllBooks("title",false)
        local big=top()
        assert(big.block_count==12017 and #big.full_item_table==251)
        big:gotoBlock(big.block_total);assert(big.block_last==12017)
        big:applySearch("QA 12005")
        assert(#big.item_table==1 and big.item_table[1].text=="QA 12005")
        snap("15-large-library-search")
        record(string.format("METRIC large catalog CPU seconds %.3f, Lua heap KiB %.0f",os.clock()-started,collectgarbage("count")))
        pass("12,017 database entries, no 10,000 cap, final page and high-ID search")
        ui:returnToRoot()
        collectgarbage("collect")
        record(string.format("METRIC heap after closing large list KiB %.0f",collectgarbage("count")))
        local upd=require("libraryxupdater")
        lfs.mkdir(base.."/update-test")
        lfs.mkdir(base.."/update-test/libraryx.koplugin")
        local ok,err=upd._installStaged(base.."/package.zip",base.."/update-test/libraryx.koplugin","2.0.0-beta.6-cover-cache")
        assert(ok,tostring(err))
        assert(lfs.attributes(base.."/update-test/libraryx.koplugin/icons/book.svg","mode")=="file")
        pass("actual ZIP staged install with nested SVG assets")
        Lifecycle.closeAll()
    end
    nextStep(1)
end
