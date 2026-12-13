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
local function ensure_folder(settings)
    assert(type(settings)=='string' and settings:sub(1,1)=='/' and
        #settings>4 and #settings<1024,'absolute settings folder required')
    local parent=lfs.symlinkattributes(settings)
    assert(parent and parent.mode=='directory','invalid settings directory')
    local folder=settings..'/crossreader-profile-archives'
    local existing=lfs.symlinkattributes(folder)
    if existing and existing.mode~='directory' then
        error('unsafe profile archive directory')
    end
    if not existing then
        assert(lfs.mkdir(folder),'cannot create private profiles folder')
    end
    assert(ffi.C.chmod(folder,448)==0,'cannot secure profile folder')
    return folder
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
local function safe_write(path,bytes)
    if type(bytes)~='string' or #bytes>65536 then
        return nil,'settings archive too large'
    end
    local C=ffi.C
    local fd=C.open(path,bit.bor(C.O_WRONLY,C.O_CREAT,128,C.O_CLOEXEC),384)
    if fd<0 then return nil,'cannot safely create new file' end
    local offset=0
    local good=true
    while offset<#bytes do
        local written=C.write(fd,bytes:sub(offset+1),#bytes-offset)
        if written<=0 then good=false;break end
        offset=offset+tonumber(written)
    end
    if C.fchmod(fd,384)~=0 or C.fsync(fd)~=0 then good=false end
    C.close(fd)
    if not good then os.remove(path);return nil,'settings file write failed' end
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
    local folder=ensure_folder(settings)
    local name='styles-'..os.date('!%Y%m%d-%H%M%S')..
        '-'..entropy()..'.crpref'
    if not valid_filename(name) then return nil,'invalid generated archive name' end
    local path=folder..'/'..name
    if mode(path) or mode(path..'.part') then
        return nil,'profile archive filename collision'
    end
    local ok,reason=safe_write(path..'.part',bytes)
    if not ok then return nil,reason end
    local f=io.open(path..'.part','rb')
    if not f then os.remove(path..'.part');return nil,'cannot recheck written file' end
    local back=f:read('*a');f:close()
    if back~=bytes or not os.rename(path..'.part',path) then
        os.remove(path..'.part')
        return nil,'profile archive verification failed'
    end
    local dfd=ffi.C.open(folder,ffi.C.O_RDONLY)
    if dfd>=0 then
        local durable=ffi.C.fsync(dfd)
        ffi.C.close(dfd)
        if durable~=0 then return nil,'profile folder not synced' end
    end
    local decoded=assert(M.read(settings,name))
    if decoded.schema~=1 then return nil,'saved archive unreadable' end
    return name,#bytes
end
return M
