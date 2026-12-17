"""Add catalog-entity favorites to the Suite's pinned LibraryX base."""
def patch(files,root):
    prefix='libraryx.koplugin/'
    for name in ('libraryxfavorites.lua','libraryxfavoritesui.lua'):
        files[prefix+name]=(root/'suite_extensions/libraryx.koplugin'/name).read_bytes()
    def edit(name,changes):
        k=prefix+name
        s=files[k].decode('utf-8')
        for a,b in changes:
            assert s.count(a)==1,(name,a,s.count(a))
            s=s.replace(a,b,1)
        files[k]=s.encode('utf-8')
    edit('_meta.lua',[('version = "2.1.0"','version = "2.2.0"')])
    edit('storage.lua',[
        ('local SCHEMA_VERSION = 6','local SCHEMA_VERSION = 7'),
        ('    require("libraryxremote").rebase(self.db)','''    if version<7 then
        self.db:exec("BEGIN IMMEDIATE;")
        local ok,err=pcall(function()
            require("libraryxfavorites").schema(self.db)
            self.db:exec("PRAGMA user_version=7;")
        end)
        if ok then self.db:exec("COMMIT;") else self.db:exec("ROLLBACK;");error(err) end
    end
    require("libraryxremote").rebase(self.db)''')
    ])
    edit('libraryxi18n.lua',[
        ('        favorites = "Favorites",','''        favorites = "Favorites",
        favorite_author = "Author",
        favorite_series = "Series",
        favorite_folder = "Folder",
        favorite_group_unavailable = "There are no indexed books for this favorite yet. The favorite is retained.",
        favorite_group_unsupported = "This catalog object cannot be saved as a favorite.",'''),
        ('        favorites = "Избранное",','''        favorites = "Избранное",
        favorite_author = "Автор",
        favorite_series = "Серия",
        favorite_folder = "Папка",
        favorite_group_unavailable = "В каталоге пока нет книг для этого избранного. Запись сохранена.",
        favorite_group_unsupported = "Этот объект каталога нельзя сохранить в избранное.",''')
    ])
    edit('libraryui.lua',[
        ('local Remote=require("libraryxremote")','local Remote=require("libraryxremote")\nlocal EntityFavorites=require("libraryxfavoritesui")'),
        # Search in a mixed favorites view filters its shortcuts, not the
        # contents of a destination catalog reached by tapping the shortcut.
        ('and view.current_query and view.current_query~="" then queries[#queries+1]=view.current_query end','and r.kind~="favorites" and view.current_query and view.current_query~="" then queries[#queries+1]=view.current_query end'),
        ('''                callback = function() self:showGotoAuthor(a) end,''','''                callback = function() self:showGotoAuthor(a) end,
                hold_callback = function() EntityFavorites.actions(self,"author",a.name) end,'''),
        ('''            callback = function()
                self:showGotoSeries(series)
            end,''','''            callback = function()
                self:showGotoSeries(series)
            end,
            hold_callback = function() EntityFavorites.actions(self,"series",series) end,'''),
        ('''        callback = function() self:showFolder(Catalog.dirname(book.path) or "/",true) end,''','''        callback = function() self:showFolder(Catalog.dirname(book.path) or "/",true) end,
        hold_callback = function() self:folderActions(Catalog.dirname(book.path) or "/") end,'''),
        ('''                    rows[#rows+1]={text=name,libraryx_outline="folder",callback=function()
                        if route.kind=="author_series" then self:showAuthorSeries({id=route.id,name=route.name},path)
                        elseif route.kind=="goto_series" then self:showGotoSeries(path)
                        else self:openSeries(path,L("series").." / "..path) end
                    end}''','''                    rows[#rows+1]={text=name,libraryx_outline="folder",callback=function()
                        if route.kind=="author_series" then self:showAuthorSeries({id=route.id,name=route.name},path)
                        elseif route.kind=="goto_series" then self:showGotoSeries(path)
                        else self:openSeries(path,L("series").." / "..path) end
                    end,hold_callback=function()
                        if route.kind=="author_series" then
                            EntityFavorites.actions(self,"author_series",path,tonumber(route.id)==0 and "" or route.name)
                        else EntityFavorites.actions(self,"series",path) end
                    end}'''),
        ('''rows[#rows+1]={name=n,count=#group,callback=function() self:showAuthorSeries(author,n) end}''','''rows[#rows+1]={name=n,count=#group,callback=function() self:showAuthorSeries(author,n) end,
            hold_callback=function() EntityFavorites.actions(self,"author_series",n,tonumber(author.id)==0 and "" or author.name) end}'''),
        ('''if counts[a.name] then rows[#rows+1]={name=a.name,sort_name=a.sort_name,count=counts[a.name],callback=function() self:showAuthor(a) end} end''','''if counts[a.name] then rows[#rows+1]={name=a.name,sort_name=a.sort_name,count=counts[a.name],callback=function() self:showAuthor(a) end,
            hold_callback=function() EntityFavorites.actions(self,"author",a.name) end} end'''),
        ('''rows[#rows+1]={name=sr,count=count,callback=function() self:openSeries(sr,L("series").." / "..sr) end}''','''rows[#rows+1]={name=sr,count=count,callback=function() self:openSeries(sr,L("series").." / "..sr) end,
            hold_callback=function() EntityFavorites.actions(self,"series",sr) end}'''),
        ('''    Popup.showRows({
        {outline="folder",text=marks[path] and L("unbookmark_folder")''','''    Popup.showRows({
        {outline="favorite",text=L("favorites"),callback=function() EntityFavorites.edit(self,"folder",path) end},
        {outline="folder",text=marks[path] and L("unbookmark_folder")'''),
        ('''    local title=L("favorites") .. " / " .. self:favoriteLabel(selected_slug)
    local menu''','''    local title=L("favorites") .. " / " .. self:favoriteLabel(selected_slug)
    local groups=EntityFavorites.rows(self,selected_slug)
    local menu'''),
        ('''            route={kind="favorites",slug=selected_slug},sort_context="favorites",
            header_left_icon="appbar.menu",''','''            route={kind="favorites",slug=selected_slug},sort_context="favorites",
            folder_rows=groups,
            header_left_icon="appbar.menu",'''),
        ('''            onMenuReady=function(m) menu=m end,''','''            onMenuReady=function(m) menu=m;m.libraryx_favorite_rows=groups end,''')
    ])
