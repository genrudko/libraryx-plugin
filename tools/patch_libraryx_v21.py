"""Remote catalog integration for the pinned LibraryX 2.0 base.
All modifications remain within Suite plugin directories.
"""
def patch(files,root):
    prefix='libraryx.koplugin/'
    for name in ('libraryxremote.lua','libraryxremotehttp.lua','libraryxremoteui.lua'):
        files[prefix+name]=(root/'suite_extensions/libraryx.koplugin'/name).read_bytes()
    def edit(name,changes):
        k=prefix+name
        s=files[k].decode('utf-8')
        for a,b in changes:
            assert s.count(a)==1,(name,a,s.count(a))
            s=s.replace(a,b,1)
        files[k]=s.encode('utf-8')
    edit('_meta.lua',[('version = "2.0.0"','version = "2.1.0"')])
    edit('storage.lua',[
        ('local SCHEMA_VERSION = 5','local SCHEMA_VERSION = 6'),
        ('    return self.db\nend\n\nfunction Storage:close()', '''    if version<6 then
        local R=require("libraryxremote")
        R.schema(self.db)
        self.db:exec("PRAGMA user_version=6;")
    end
    require("libraryxremote").rebase(self.db)
    return self.db
end

function Storage:close()''')])
    edit('libraryrepo.lua',[
        ('              AND (scan_token IS NULL OR scan_token <> ?);','''              AND (scan_token IS NULL OR scan_token <> ?)
              AND NOT EXISTS (SELECT 1 FROM lx_remote_books r WHERE r.path=books.path);'''),
        ('db:exec("UPDATE books SET active=0, metadata_version=0;")','db:exec("UPDATE books SET active=0, metadata_version=0 WHERE NOT EXISTS (SELECT 1 FROM lx_remote_books r WHERE r.path=books.path);")')])
    edit('scanner.lua',[
        ('    local function visit(dir)\n','''    local function visit(dir)
        local managed=require("libraryxremote").root()
        if dir==managed or dir:sub(1,#managed+1)==managed.."/" or dir:match("/%.libraryx%-remote$") or dir:match("/%.libraryx%-remote%-auth$") then return true end
''')])
    edit('libraryui.lua',[
        ('local SuiteFeatures=require("readerx_library_features")','local SuiteFeatures=require("readerx_library_features")\nlocal Remote=require("libraryxremote")\nlocal function remoteUI()return require("libraryxremoteui")end'),
        ('        local context = {}\n','''        local context = {}
        local remote_label=remoteUI().label(b.path)
        if remote_label then context[#context+1]=remote_label end
'''),
        ('''    if lfs.attributes(full.path,"mode")~="file" then UIManager:show(InfoMessage:new{text=L("missing_book")});return end''',
         '''    local cached=lfs.attributes(full.path,"mode")=="file"
    if not cached and not Remote.lookup(self.repo,full.path) then UIManager:show(InfoMessage:new{text=L("missing_book")});return end'''),
        ('    if bookinfo then\n        local ok,image=pcall(bookinfo.getCoverImage','    if cached and bookinfo then\n        local ok,image=pcall(bookinfo.getCoverImage'),
        ('''function LibraryUI:openBook(menu, book)
    if lfs.attributes(book.path,"mode")~="file" then''',
         '''function LibraryUI:openBook(menu, book)
    if Remote.lookup(self.repo,book.path) and lfs.symlinkattributes(book.path,"mode")~="file" then
        return remoteUI().download(self,book,function(localbook) self:openBook(menu,localbook)end)
    end
    if lfs.attributes(book.path,"mode")~="file" then'''),
        ('''function LibraryUI:showBookActions(menu,book)
    local pos=menu and menu.last_tap or {}''',
         '''function LibraryUI:showBookActions(menu,book)
    if Remote.lookup(self.repo,book.path) then return remoteUI().actions(self,menu,book)end
    local pos=menu and menu.last_tap or {}'''),
        ('''{outline="folder",text=G_reader_settings:readSetting("language","en"):sub(1,2)=="ru" and "Сетевая библиотека (OPDS)" or "Network library (OPDS)",callback=function() SuiteFeatures.openNetwork(self,self.root_query) end},''',
         '''{outline="folder",text=G_reader_settings:readSetting("language","en"):sub(1,2)=="ru" and "Сетевая библиотека (OPDS)" or "Network library (OPDS)",callback=function() SuiteFeatures.openNetwork(self,self.root_query) end},
                {outline="folder",text=G_reader_settings:readSetting("language","en"):sub(1,2)=="ru" and "Сетевые хранилища" or "Network storage",callback=function()remoteUI().show(self)end},''')])
    edit('main.lua',[
        ('        if not ok then Debug.log("reading state update failed",err) end','''        if not ok then Debug.log("reading state update failed",err) end
        if ok and require("libraryxremote").managed(file) then
            local good,why=pcall(require("libraryxremoteui").afterClose,self,file,percent,status)
            if not good then Debug.log("remote cache cleanup prompt failed",why)end
        end'''),
        ('''function LibraryX:openLastBook(from_menu)
    local path = self:getLastBookPath()''',
         '''function LibraryX:openLastBook(from_menu)
    local path = self:getLastBookPath()
    if not path then
        local repo=LibraryRepo.new()
        local R=require("libraryxremote")
        local last=G_reader_settings:readSetting("lastfile")
        local b=R.managed(last) and R.book(repo,last) or nil
        if not b then local recent=repo:listRecent(1)[1];if recent and R.managed(recent.path)then b=recent end end
        repo.storage:close()
        if b then return (self.library_ui or LibraryUI.new(self)):openBook(from_menu,b)end
    end''')])
    k=prefix+'readerx_library_features.lua'
    s=files[k].decode('utf-8')
    a=' out[#out+1]=M.rootEntry("settings",'
    assert s.count(a)==1
    s=s.replace(a,''' out[#out+1]=M.rootEntry("remote_storage",tr("Сетевые хранилища","Network storage"),tr("Облачные книги и скачивание по запросу","Cloud books and on-demand download"),"folder",function()require("libraryxremoteui").show(ui)end,
  tr("Облачные книги участвуют в общем каталоге; скачиваются только при открытии.","Cloud books join the shared catalog; downloaded only on demand."))
'''+a)
    # Search in the common catalog includes remote metadata.
    s=s.replace('text=tr("Локально","Local")','text=tr("В библиотеке","In library")')
    files[k]=s.encode('utf-8')
