-- Local private CRPREF1 transfer archive. No fonts, keys or device settings.
-- SHA-256 detects accident, NOT malicious forgery. Files are plaintext.
local ROOT=assert(debug.getinfo(1,'S').source:match('^@(.+)/settings_capsule_file%.lua$'))
local Capsule=dofile(ROOT..'/settings_capsule.lua')
local lfs=require('libs/libkoreader-lfs')
local ffi=require('ffi')
local bit=require('bit')
require('ffi/posix_h')
pcall(ffi.cdef,'int fchmod(int fd, unsigned int mode);')
pcall(ffi.cdef,'int chmod(const char *path, unsigned int mode);')
local M={}
local function mode(path)return lfs.symlinkattributes(path,'mode')end
-- KOReader on Kindle normally returns "./settings". Resolve against the
-- actual process directory, not the plugin directory.
local function absolute(settings)
    assert(type(settings)=='string' and #settings>0 and #settings<1024
        and not settings:find('%z'),'invalid settings directory')
    if settings:sub(1,1)~='/' then
        settings=assert(lfs.currentdir())..'/'..settings
    end
    local parts={}
    for part in settings:gmatch('[^/]+') do
        assert(part~='..','unsafe settings directory')
        if part~='.' then parts[#parts+1]=part end
    end
    local path='/'..table.concat(parts,'/')
    assert(#path>4 and #path<1024,'invalid absolute settings directory')
    return path
end
-- Use the longest actual mount match. FAT has mount-wide permissions,
-- not private per-file POSIX modes. Never waive chmod on other filesystems.
local function fat_mount(path)
    local f=io.open('/proc/self/mountinfo','r')
    if not f then return false end
    local best,kind=-1,nil
    for line in f:lines() do
        local mount,fs=line:match('^%S+ %S+ %S+ %S+ (%S+) .- %- (%S+) ')
        if mount then
            mount=mount:gsub('\\(%d%d%d)',function(n)
                local v=tonumber(n,8)
                return v and string.char(v) or '\\'..n
            end)
            if (path==mount or mount=='/' or path:sub(1,#mount+1)==mount..'/')
                and #mount>=best then best,kind=#mount,fs end
        end
    end
    f:close()
    return kind=='vfat' or kind=='msdos' or kind=='exfat'
end
local function ensure_folder(settings)
    settings=absolute(settings)
    local parent=lfs.symlinkattributes(settings)
    assert(parent and parent.mode=='directory','invalid settings directory')
    local folder=settings..'/crossreader-profile-archives'
    local existing=lfs.symlinkattributes(folder)
    if existing and existing.mode~='directory' then
        error('unsafe profile archive directory')
    end
    if not existing then
        local ok,err=lfs.mkdir(folder)
        assert(ok,'cannot create archive folder: '..tostring(err))
    end
    local fat=fat_mount(folder)
    if not fat then
        assert(ffi.C.chmod(folder,448)==0,'cannot secure profile folder; errno='..ffi.errno())
        assert(lfs.symlinkattributes(folder,'permissions')=='rwx------',
            'profile folder permissions not verified')
    end
    return folder,fat
end
function M.folder(settings)
    return ensure_folder(settings)
end
local function valid_filename(name)
    return type(name)=='string' and #name==54 and
       name:match('^styles%-%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d%-[0-9a-f]+%.crpref$')~=nil
end
local function entropy()
    local f=assert(io.open('/dev/urandom','rb'),'no secure entropy')
    local b=f:read(12);f:close()
    assert(b and #b==12,'no random archive identifier')
    return b:gsub('.',function(c)return string.format('%02x',c:byte())end)
end
local function safe_write(path,bytes,fat)
    if type(bytes)~='string' or #bytes>65536 then
        return nil,'settings archive too large'
    end
    local C=ffi.C
    local fd=C.open(path,bit.bor(C.O_WRONLY,C.O_CREAT,128,C.O_CLOEXEC),ffi.cast("unsigned int",384))
    if fd<0 then return nil,'cannot safely create new file; errno='..ffi.errno() end
    local offset=0
    local good=true
    while offset<#bytes do
        local written=C.write(fd,bytes:sub(offset+1),#bytes-offset)
        if written<=0 then good=false;break end
        offset=offset+tonumber(written)
    end
    local reason
    if not good then reason='settings file write failed; errno='..ffi.errno() end
    if not fat and C.fchmod(fd,384)~=0 then
        reason='cannot secure profile file; errno='..ffi.errno()
    end
    if C.fsync(fd)~=0 then reason='settings file sync failed; errno='..ffi.errno() end
    if C.close(fd)~=0 then reason='settings file close failed; errno='..ffi.errno() end
    if not fat and lfs.symlinkattributes(path,'permissions')~='rw-------' then
        reason='profile file permissions not verified'
    end
    if reason then os.remove(path);return nil,reason end
    return true
end
function M.list(settings)
    local folder=ensure_folder(settings)
    local files={}
    for entry in lfs.dir(folder) do
        if valid_filename(entry) and mode(folder..'/'..entry)=='file' then
            files[#files+1]=entry
        end
    end
    table.sort(files,function(a,b)return a>b end)
    return files
end
function M.read(settings,name)
    if not valid_filename(name) then return nil,'invalid profile filename' end
    local folder=ensure_folder(settings)
    local path=folder..'/'..name
    local info=lfs.symlinkattributes(path)
    if not info or info.mode~='file' or info.size>65536 or info.size<90 then
        return nil,'missing or unsafe profile archive file'
    end
    local file=io.open(path,'rb')
    if not file then return nil,'could not read profile archive' end
    local bytes=file:read(65537);file:close()
    if not bytes or #bytes>65536 then return nil,'profile archive too large' end
    return Capsule.decode(bytes)
end
function M.create(settings,content)
    local bytes,reason=Capsule.encode(content)
    if not bytes then return nil,reason end
    local folder,fat=ensure_folder(settings)
    local name='styles-'..os.date('!%Y%m%d-%H%M%S')..
        '-'..entropy()..'.crpref'
    if not valid_filename(name) then return nil,'invalid generated archive name' end
    local path=folder..'/'..name
    if mode(path) or mode(path..'.part') then
        return nil,'profile archive filename collision'
    end
    local ok,reason=safe_write(path..'.part',bytes,fat)
    if not ok then return nil,reason end
    local f=io.open(path..'.part','rb')
    if not f then os.remove(path..'.part');return nil,'cannot recheck written file' end
    local back=f:read('*a');f:close()
    if back~=bytes or mode(path) or not os.rename(path..'.part',path) then
        os.remove(path..'.part')
        return nil,'profile archive verification failed'
    end
    local dfd=ffi.C.open(folder,ffi.C.O_RDONLY)
    if dfd<0 then return nil,'cannot open archive folder; errno='..ffi.errno() end
    local durable=ffi.C.fsync(dfd)
    local err=ffi.errno()
    ffi.C.close(dfd)
    -- Some FAT implementations cannot fsync directories. File sync,
    -- byte-for-byte readback and checked decode remain mandatory.
    if durable~=0 and not (fat and (err==22 or err==95)) then
        return nil,'profile folder not synced; errno='..err
    end
    local decoded=assert(M.read(settings,name))
    if decoded.schema~=1 then return nil,'saved archive unreadable' end
    return name,#bytes,fat,folder
end
return M
