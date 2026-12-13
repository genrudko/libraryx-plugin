-- Isolated runtime, real KOReader rendering and input dispatch.
return function(ui,base)
    local UI=require("ui/uimanager")
    local S=require("libraryxsettings")
    local F=require("libraryxfilters")
    local L=require("libraryxi18n").t
    local G=require("libraryxlayout")
    local Screen=require("device").screen
    local fs=require("libs/libkoreader-lfs")
    local log=assert(io.open(base.."/parity.log","w"))
    local n=0
    local function pass(id,detail) n=n+1;log:write("PASS ",id," ",detail or "","\n");log:flush() end
    local function top() return UI:getTopmostVisibleWidget() end
    local function shot(name) UI:forceRePaint();Screen:shot(base.."/reports/"..name..".png") end
    local function select(v,i)
        v:onGotoPage(math.ceil(i/v.g.capacity))
        local r=G.item(v.g,i-v.first+1)
        assert(v:dispatch({pos={x=r.x+math.floor(r.w/2),y=r.y+math.floor(r.h/2)}},false))
    end
    local function root() ui:returnToRoot();return ui.plugin.library_menu end
    local function tiles(v) assert(v.view_mode=="tile" and v.g.cols==3,tostring(v.title)) end
    local function count() return ui:rootSummary().books end
    local function find(v,needle)
        for i,row in ipairs(v.item_table) do if row.text:find(needle,1,true) then return i end end
        error("missing "..needle.." in "..tostring(v.title))
    end
    local function index()
        local scanner=require("scanner").new(ui.plugin.ui,ui.repo)
        local st=scanner:scanRoot(base.."/Books",{respect_nomedia=true})
        assert(st.errors==0 and st.indexed==14,require("util").tableToString and require("util").tableToString(st) or st.indexed)
    end
    local function run()
        if os.getenv("LX_RESTORE")=="1" then
            local v=top()
            assert(v.nav_route and v.nav_route.kind=="books" and v.block==2 and v.current_query=="QA 1")
            assert(v.view_mode=="tile" and v.page==2)
            assert(#ui.menus==2)
            pass("N11","actual second process restored route, mode, search, block, page")
            return
        end
        S.set("first_letter_threshold",512);S.set("catalog_filters",{});ui.filters={}
        S.set("filter_list",true);S.set("hide_duplicates",false);S.set("tap_read",false)
        S.set("scan_aliases",false);S.set("library_page_limit",250)
        ui:returnToRoot();ui:setRootSearch("");index();ui:refreshRoot();assert(count()==14)
        local r=root();r:setViewMode("tile");tiles(r);shot("parity-root-tile");pass("V01","root tile")
        select(r,2);local a=top();tiles(a);shot("parity-authors-tile")
        select(a,1);local b=top();tiles(b);shot("parity-author-books-tile");pass("V02,N03","author tiles and mixed list")
        b:setViewMode("simple");assert(a.view_mode=="simple" and r.view_mode=="simple")
        b:setViewMode("tile");assert(a.view_mode=="tile" and r.view_mode=="tile");pass("V04","global mode propagation")
        root();ui:showSeries();local sr=top();tiles(sr);shot("parity-series-tile");select(sr,1);tiles(top())
        root();ui:showTitles();tiles(top());shot("parity-titles-tile");assert(#top().item_table==14);pass("N04,N05","series and direct titles")
        root();S.set("first_letter_threshold",-1);ui:showAuthors();a=top();tiles(a);select(a,1);tiles(top());assert(top().nav_route.letter)
        root();ui:showTitles();select(top(),1);assert(top().nav_route.letter);pass("N02","author and title letter levels")
        S.set("first_letter_threshold",512)
        root();ui:showFolders();tiles(top());select(top(),1);local folder=top();tiles(folder)
        shot("parity-folders-tile");select(folder,find(folder,"nested"));assert(top().nav_route.path==base.."/Books/nested");tiles(top());assert(#top().item_table==2)
        pass("V03,N06","nested folders and books")
        root();ui:showDataFilters();tiles(top());shot("parity-filters-tile");select(top(),1);local choices=top()
        assert(choices.kind=="choice" and choices.g.cols==1);shot("parity-language-selector");select(choices,find(choices,"EN"));assert(ui.filters.language=="EN")
        assert(count()==4);pass("V05,F01","filter values and root counts")
        root();ui:showAllBooks();assert(#top().item_table==4)
        root();ui:showTitles();assert(#top().item_table==4)
        root();ui:openRandomBook();local random=top();local old=random.item_table[1].path
        random.onMoreTap();assert(random.item_table[1].path~=old);assert(F.language(random.item_table[1].libraryx_book)=="EN")
        pass("N07,F07","global filters in books, titles, random reroll")
        root();ui:clearFilters();assert(count()==14)
        r=root();S.set("filter_list",false);ui:refreshRoot();assert(#r.item_table>8);S.set("filter_list",true);ui:refreshRoot();assert(#r.item_table==8);pass("N01,F06","direct and grouped filters")
        ui:setRootSearch("СЕВЕРНЫЙ ВЕТЕР 0");assert(count()==9);ui:showAllBooks();assert(#top().item_table==9);root();ui:setRootSearch("");pass("N10","root search inherited")
        ui:showDataFilters();ui:showFilterValues("genres",L("filter_genres"));local v=top()
        local raw=find(v,"sf");select(v,raw);assert(ui.filters.genres.sf==1);select(v,raw);assert(ui.filters.genres.sf==-1);select(v,raw);assert(not ui.filters.genres)
        root();ui:showAllBooks();local list=top();local book=list.item_table[1].libraryx_book
        list:hold(list.item_table[1]);shot("parity-book-context");UI:close(top())
        ui:showGoTo(book);tiles(top());shot("parity-goto-tile");select(top(),#top().item_table);assert(top().nav_route.kind=="goto_folder")
        pass("N09,F02,V08","goto folder and genre tristate")
        root();ui:showAllBooks();list=top();book=list.item_table[1].libraryx_book
        local cats=ui.repo:listFavoriteCollections();assert(#cats==6)
        S.set("category_names",{[cats[1].slug]="QA custom"})
        ui:showFavoriteDialog(book);v=top();assert(v.item_table[1].text=="QA custom");select(v,1);select(v,2)
        assert(ui.repo:hasFavorite(book.id,cats[1].slug) and ui.repo:hasFavorite(book.id,cats[2].slug))
        UI:close(v);pass("R04","renamed category and multi-membership")
        ui:returnToRoot();ui:showLast100();assert(top().nav_route.kind=="recent");root()
        pass("N08","recent catalog")
        local idx=require("indexer").new(ui.plugin.ui,ui.repo)
        local stats=require("scanner").new(ui.plugin.ui,ui.repo,idx):scanRoot(base.."/Books/nested",{force_reindex=true})
        assert(stats.indexed==2 and count()==14);pass("S01","subfolder rescan isolated")
        local db=ui.repo.storage:open()
        db:exec([[WITH RECURSIVE seq(n) AS (SELECT 1 UNION ALL SELECT n+1 FROM seq WHERE n<12005)
            INSERT INTO books(path,directory,filename,filesize,filemtime,scanned_at,added_at,title,sort_title,language,format,active)
            SELECT '/qa-synthetic/'||n||'.fb2','/qa-synthetic',n||'.fb2',10,1,1,1,printf('QA %05d',n),printf('qa %05d',n),'en','FB2',1 FROM seq;]])
        ui:refreshRoot();S.set("library_page_limit",250);ui:showAllBooks("title",false);list=top()
        list:applySearch("QA 1");assert(list.block_count==2006 and #list.item_table==251);list:gotoBlock(2)
        assert(list.block_first==251 and list.block_last==500 and #list.item_table==252)
        list:onGotoPage(2);ui:persistNavigation()
        local st=S.get("navigation_state");assert(st.frames[2].route.block==2 and st.frames[2].page==2)
        pass("N12,P01","logical blocks, global search 12005 rows and saved position")
        shot("parity-block-page")
    end
    UI:scheduleIn(0.5,function()
        local ok,err=xpcall(run,debug.traceback)
        if not ok then log:write("FAIL ",tostring(err),"\n");print(err) else log:write("PASS TOTAL ",n,"\n") end
        log:close();UI:quit(ok and 0 or 1)
    end)
end
