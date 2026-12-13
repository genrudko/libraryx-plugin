return function(ui,base)
    local UI=require("ui/uimanager")
    local S=require("libraryxsettings")
    local F=require("libraryxfilters")
    local G=require("libraryxlayout")
    local L=require("libraryxi18n").t
    local fs=require("libs/libkoreader-lfs")
    local Reader=require("apps/reader/readerui")
    local log=assert(io.open(base.."/actions.log","w"))
    local n=0
    local function pass(id,msg) n=n+1;log:write("PASS ",id," ",msg,"\n");log:flush() end
    local function top() return UI:getTopmostVisibleWidget() end
    local function root() ui:returnToRoot();return ui.plugin.library_menu end
    local function tap(v,r,hold) assert(v:dispatch({pos={x=r.x+math.floor(r.w/2),y=r.y+math.floor(r.h/2)}},hold)) end
    local function slot(v,i,hold)
        v:onGotoPage(math.ceil(i/v.g.capacity))
        tap(v,G.item(v.g,i-v.first+1),hold)
    end
    local function popupChoice(p,label)
        local h=0
        for _,r in ipairs(p.rows) do
            if not r.disabled then h=h+1 end
            if r.text==label then assert(not r.disabled);tap(p,p.hits[h].r);return end
        end
        error("missing popup: "..label)
    end
    local function find(v,needle)
        for i,row in ipairs(v.item_table) do if row.text:find(needle,1,true) then return i end end
        error("missing "..needle)
    end
    local function fixtureScan()
        S.set("catalog_filters",{});ui.filters={};S.set("hide_duplicates",false)
        S.set("scan_aliases",false);S.set("first_letter_threshold",512)
        S.set("view_mode","metadata");S.set("tap_read",false);S.set("filter_list",true)
        ui:returnToRoot();ui:setRootSearch("")
        local scanner=require("scanner").new(ui.plugin.ui,ui.repo)
        local st=scanner:scanRoot(base.."/Books",{respect_nomedia=true})
        assert(st.errors==0 and st.indexed==14)
        ui:refreshRoot();assert(ui:rootSummary().books==14)
    end
    local list,book
    local steps={}
    steps[1]=function()
        fixtureScan()
        local r=root();r:setViewMode("tile");ui:showAllBooks();list=top()
        assert(list.page_num>1)
        local g=list.g;local h=g.bottom-g.top
        tap(list,{x=g.rail_x,y=g.top+math.floor(h*.64),w=g.rail,h=math.floor(h*.29)},true);assert(list.page==list.page_num)
        tap(list,{x=g.rail_x,y=g.top+math.floor(h*.18),w=g.rail,h=math.floor(h*.30)},true);assert(list.page==1)
        list:applySearch("СЕВЕРНЫЙ ВЕТЕР 0");tap(list,{x=g.margin,y=g.margin,w=g.px(64),h=g.bar},false)
        assert(not list.current_query and not list.closed)
        tap(list,{x=g.margin,y=g.margin,w=g.px(64),h=g.bar},true);assert(top()==r)
        pass("V06","real hit targets for first/last page and back/root")
        ui:showAuthors();local a=top()
        a:applySearch("Илья");slot(a,1);local sub=top()
        for _,row in ipairs(sub.item_table) do if row.libraryx_book then assert(row.libraryx_book.authors:find("Илья",1,true)) end end
        pass("N10","ancestor search scope")
        root();ui:showAllBooks("title",false);list=top()
        list.onSortTap();popupChoice(top(),L("sort_author"))
        assert(ui:getSortMode()=="author")
        root();ui:showFolder(base.."/Books");local folder=top()
        folder.onSortTap();popupChoice(top(),L("sort_size"))
        local mode=ui:contextSort("folder_books","filename")
        assert(mode=="size" and ui:getSortMode()=="author")
        folder.onSortTap();popupChoice(top(),L("sort_extension"))
        assert(ui:contextSort("folder_books","filename")=="extension")
        folder.onSortTap();popupChoice(top(),L("sort_filename"))
        assert(ui:contextSort("folder_books","filename")=="filename")
        pass("N13,N14","independent sort contexts and folder sort menu")
        root();ui:showFolders();local folders=top();local path=base.."/Books/nested"
        ui:folderActions(path);popupChoice(top(),L("bookmark_folder"));assert(S.get("folder_bookmarks")[path])
        root();ui:showFolders();folders=top();assert(find(folders,"/nested"))
        slot(folders,find(folders,"/nested"),true);popupChoice(top(),L("unbookmark_folder"))
        assert(not S.get("folder_bookmarks")[path]);assert(#top().item_table==1)
        pass("S07","folder bookmark addition/removal and immediate refresh")
        root();ui:showDataFilters();ui:showFilterValues("scan_date",L("filter_scan_date"));local v=top()
        assert(#v.item_table>=2);slot(v,2);assert(ui.filters.scan_date and F.scanDate(ui:catalogBooks()[1])==ui.filters.scan_date)
        root();ui:clearFilters();ui:showFilterValues("format",L("filter_format"));v=top();slot(v,find(v,"FB2"));assert(ui.filters.format=="FB2" and ui:rootSummary().books==14)
        root();ui:clearFilters();ui:showFilterValues("novelty",L("filter_file_novelty"));v=top();slot(v,2);assert(ui.filters.novelty=="last_7_days")
        root();ui:clearFilters();ui.filters.text="2009";ui:saveFilters();assert(ui:rootSummary().books==2)
        pass("F03,F04,F05","scan timestamp, novelty, format, actual CREngine year filter")
        root();ui:clearFilters()
        local f=assert(io.open(base.."/aliases.utf8.txt","w"));f:write("Илья Романов=QA Canonical\n");f:close()
        S.set("scan_aliases",true);S.set("aliases_path",base.."/aliases.utf8.txt")
        local idx=require("indexer").new(ui.plugin.ui,ui.repo)
        local scanner=require("scanner").new(ui.plugin.ui,ui.repo,idx)
        local st=scanner:scanRoot(base.."/Books",{force_reindex=true,respect_nomedia=true})
        assert(st.indexed==14);ui:refreshRoot();assert(ui:rootSummary().authors["QA Canonical"])
        S.set("scan_aliases",false)
        st=require("scanner").new(ui.plugin.ui,ui.repo):scanRoot(base.."/Books",{force_reindex=true,respect_nomedia=true})
        assert(st.indexed==14);ui:refreshRoot();assert(not ui:rootSummary().authors["QA Canonical"])
        pass("S06","real alias file applied and reversed by full rescan")
        root()
        local scan=require("scanner").new(ui.plugin.ui,ui.repo)
        local st=scan:scanRoot(base.."/formats",{force_reindex=true,exclude_extensions="fb2"})
        assert(st.indexed==1 and st.unsupported==3)
        st=scan:scanRoot(base.."/formats",{force_reindex=true,simple_types=true})
        assert(st.errors==0 and st.indexed==4);ui:refreshRoot();assert(ui:rootSummary().books==18)
        S.set("hide_duplicates",true);ui:refreshRoot()
        assert(ui:rootSummary().books==17 or ui:rootSummary().books==16)
        local hidden=true
        for _,b in ipairs(ui:catalogBooks()) do if b.path==base.."/formats/duplicate.fb2" then hidden=false end end
        assert(hidden);S.set("hide_duplicates",false);ui:refreshRoot()
        pass("S04,S05","real EPUB and TXT scan option; older duplicate hidden, not deleted")
        local delete
        for _,b in ipairs(ui:catalogBooks()) do if b.path==base.."/formats/delete.fb2" then delete=b end end
        assert(delete)
        ui:showAllBooks();local dl=top();dl:hold({libraryx_book=delete})
        popupChoice(top(),L("delete_book"));local dialog=top()
        assert(dialog.ok_callback);UI:close(dialog);dialog.ok_callback()
        assert(not fs.attributes(delete.path) and not ui.repo:getBookDetails(delete.id))
        pass("R03","native confirmation deletes only disposable file and index entry")
        root();ui:showGoTo(ui:catalogBooks()[1]);local go=top();local nn=#go.item_table
        assert(nn>=3)
        slot(go,1);assert(top().nav_route.kind=="goto_author")
        root();ui:showGoTo(ui:catalogBooks()[1]);go=top();slot(go,#go.item_table-1);assert(top().nav_route.kind=="goto_series")
        pass("N09","direct goto author and series")
        ui.repo:clearIndex()
        local sc=require("scanner").new(ui.plugin.ui,ui.repo)
        st=sc:scanRoot(base.."/Books",{force_reindex=true,respect_nomedia=true})
        assert(st.indexed==14);ui:refreshRoot()
        root();ui:showAllBooks("title",false);list=top()
        for _,row in ipairs(list.item_table) do if row.path and row.path:match("/01%.fb2$") then book=row.libraryx_book end end
        assert(book)
        S.set("tap_read",true);list:hold({libraryx_book=book});popupChoice(top(),L("book_information"));assert(top().book.path==book.path);UI:close(top())
        list:select({libraryx_book=book})
    end
    steps[2]=function()
        assert(Reader.instance and Reader.instance.document and Reader.instance.document.file==book.path)
        pass("R01","tap-to-read plus alternate information action")
        Reader.instance:onClose()
    end
    steps[3]=function()
        assert(not Reader.instance and UI:isWidgetShown(list))
        local full=ui.repo:getBookDetails(book.id);assert(full.last_read_at and full.last_read_at>0 and full.percent_finished~=nil)
        pass("R02,R05,V07","reader close persisted time and progress, returned to same view")
        root();ui:showLast100();assert(top().item_table[1].path==book.path)
        root();local absent={path=base.."/missing.fb2",id=-1,title="missing"}
        ui:openBook(nil,absent);assert(not Reader.instance);UI:close(top());ui:showBookDetails(absent);assert(not top().book);UI:close(top())
        pass("R06","missing file cannot open or preview")
        S.set("tap_read",false)
        local cats=ui.repo:listFavoriteCollections();ui.repo:setFavorite(book.id,cats[1].slug,true)
        ui.repo:clearIndex();ui:refreshRoot();assert(ui:rootSummary().books==0 and fs.attributes(book.path,"mode")=="file" and ui.repo:hasFavorite(book.id,cats[1].slug))
        local scanner=require("scanner").new(ui.plugin.ui,ui.repo)
        local st=scanner:scanRoot(base.."/Books",{force_reindex=true,respect_nomedia=true})
        assert(st.indexed==14);ui:refreshRoot();assert(ui:rootSummary().books==14 and ui.repo:hasFavorite(book.id,cats[1].slug))
        pass("S02","non-destructive clear and rebuild preserving collection membership")
    end
    local function step(i)
        UI:scheduleIn(.4,function()
            local ok,err=xpcall(steps[i],debug.traceback)
            if not ok then log:write("FAIL ",tostring(err),"\n");log:close();UI:quit(1)
            elseif i<#steps then step(i+1) else log:write("PASS TOTAL ",n,"\n");log:close();UI:quit(0) end
        end)
    end
    step(1)
end
