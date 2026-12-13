local root=assert(os.getenv("CROSSREADER_PROJECT_ROOT"))
local path=assert(os.getenv("CROSSREADER_PROFILE_TEST_DIR"))
local lfs=require("libs/libkoreader-lfs")
local original=lfs.symlinkattributes
lfs.symlinkattributes=function(p,k,...)
 if k=="permissions" and p:find("crossreader-profile-archives",1,true) then return "rwxrwxrwx" end
 return original(p,k,...)
end
local FS=dofile(root.."/readerx.koplugin/styles/settings_capsule_file.lua")
local C=dofile(root.."/readerx.koplugin/styles/settings_capsule.lua")
local S=dofile(root.."/readerx.koplugin/styles/style_profiles.lua")
local L=dofile(root.."/readerx.koplugin/styles/named_library.lua")
local capsule=assert(C.make(S.DEFAULT,L.empty(),nil))
local name,size,public=FS.create(path,capsule)
assert(name,size);assert(public and FS.read(path,name))
lfs.symlinkattributes=original
print("PASS synthetic POSIX permissions after successful chmod: portable archive still created and verified")
