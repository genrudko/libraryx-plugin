"""Add optional Suite 1.1 features without modifying the pinned upstream ZIP."""
from pathlib import Path
def patch(files,root):
    prefix='libraryx.koplugin/'
    files[prefix+'readerx_library_features.lua']=(root/'suite_extensions/libraryx.koplugin/readerx_library_features.lua').read_bytes()
    key=prefix+'libraryui.lua'
    s=files[key].decode('utf-8')
    def one(a,b):
        nonlocal s
        assert s.count(a)==1,(a,s.count(a))
        s=s.replace(a,b)
    one('local LibraryUI = {}','local SuiteFeatures=require("readerx_library_features")\nlocal LibraryUI = {}')
    one('''        local context = {}
        if opts.series_context''','''        local context = {}
        if opts.series_context then context[#context+1]=SuiteFeatures.status(b) end
        if opts.series_context''')
    # Preserve the old root list ordering and filter toggle indices.
    one('''    return items
end

function LibraryUI:showRoot()''','''    return SuiteFeatures.rootItems(self,items)
end

function LibraryUI:showRoot()''')
    one('''        onSearchTap = function()
            menu:showSearchDialog()
        end,
        onCloseLibrary = function() Lifecycle.closeAll() end,''','''        onSearchTap = function()
            SuiteFeatures.search(self,menu)
        end,
        onCloseLibrary = function() Lifecycle.closeAll() end,''')
    one('''                {outline="book",text=L("open_last_book"),callback=function() self.plugin:openLastBook(menu) end},''','''                {outline="book",text=L("open_last_book"),callback=function() self.plugin:openLastBook(menu) end},
                {outline="folder",text=SuiteFeatures.label("continue").." / "..(G_reader_settings:readSetting("language","en"):sub(1,2)=="ru" and "Умные полки" or "Smart shelves"),callback=function() SuiteFeatures.showShelves(self) end},
                {outline="folder",text=G_reader_settings:readSetting("language","en"):sub(1,2)=="ru" and "Сетевая библиотека (OPDS)" or "Network library (OPDS)",callback=function() SuiteFeatures.openNetwork(self,self.root_query) end},''')
    one('''    return self:showBooks(title,books,{
        folder_rows=#rows>0 and rows or nil,''','''    local progress=selected and SuiteFeatures.progressRow(self,books,selected)
    if progress then table.insert(rows,1,progress) end
    return self:showBooks(title,books,{
        folder_rows=#rows>0 and rows or nil,''')
    files[key]=s.encode('utf-8')
    key=prefix+'main.lua'
    s=files[key].decode('utf-8')
    one('local ROOT_KEY = "libraryx_library_root"','local SuiteFeatures=lazy("readerx_library_features")\nlocal ROOT_KEY = "libraryx_library_root"')
    one('''        self:_extendReaderMenuOrder()
        self.ui.menu:registerToMainMenu(self)''','''        self:_extendReaderMenuOrder()
        SuiteFeatures.attach(self)
        self.ui.menu:registerToMainMenu(self)''')
    one('''function LibraryX:onCloseDocument()
''','''function LibraryX:onCloseDocument()
    SuiteFeatures.detach(self)
''')
    one('''    Debug.log("scan finish",''','''    if stats.errors==0 then G_reader_settings:delSetting("readerx_library_download_pending");G_reader_settings:flush() end
    Debug.log("scan finish",''')
    one('''function LibraryX:openLibrary()
''','''function LibraryX:openCurrentSeries()
    return SuiteFeatures.openCurrentSeries(self)
end
function LibraryX:openLibrary()
''')
    files[key]=s.encode('utf-8')
