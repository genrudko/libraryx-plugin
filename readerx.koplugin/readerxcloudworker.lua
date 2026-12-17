local ffi=require("ffi")
local bit=require("bit")
local lfs=require("libs/libkoreader-lfs")
local json=require("json")
require("ffi/posix_h")
local M={}
local source=debug.getinfo(1,"S").source:sub(2)
if source:sub(1,1)~="/"then source=lfs.currentdir().."/"..source end
local script=assert(source:match("^(.*)/[^/]+$")).."/readerxcloudworker_entry.lua"
function M.run(Cloud,task,work,launcher)
 Cloud.phase(work,"worker startup")
 local encoded=json.encode(task)
 assert(#encoded<=32768,"cloud request too large")
 local input=work..".request.part"
 assert(not lfs.symlinkattributes(input),"unsafe cloud worker request")
 local fd=ffi.C.open(input,bit.bor(ffi.C.O_RDWR,ffi.C.O_CREAT,128),ffi.cast("unsigned int",384))
 assert(fd>=0,"cannot prepare cloud worker")
 local pid
 local ok,out=pcall(function()
  -- Unlink before writing any secret. The open descriptor survives exec.
  assert(os.remove(input),"cannot unlink cloud worker request")
  local off=0
  while off<#encoded do
   local n=tonumber(ffi.C.write(fd,encoded:sub(off+1),#encoded-off));assert(n and n>0,"cloud worker request write failed");off=off+n
  end
  assert(ffi.C.lseek(fd,0,ffi.C.SEEK_SET)==0,"cannot rewind cloud request")
  local args=launcher or {lfs.currentdir().."/luajit","-l","setupkoenv",script,work}
  local argv=ffi.new("char *[?]",#args+1)
  for i,s in ipairs(args)do argv[i-1]=ffi.cast("char *",s)end
  pid=ffi.C.fork()
  if pid==0 then
   -- Keep the Trapper's process group so cancellation kills both children.
   if ffi.C.dup2(fd,0)<0 then ffi.C._exit(126)end
   if fd~=0 then ffi.C.close(fd)end
   local null=ffi.C.open("/dev/null",ffi.C.O_WRONLY)
   if null>=0 then ffi.C.dup2(null,1);ffi.C.dup2(null,2);if null>2 then ffi.C.close(null)end end
   ffi.C.execvp(args[1],argv);ffi.C._exit(127)
  end
  assert(pid>0,"cloud worker fork failed")
  ffi.C.close(fd);fd=-1
  local status=ffi.new("int[1]")
  local waited
  repeat waited=ffi.C.waitpid(pid,status,0) until waited>=0 or ffi.errno()~=4
  assert(waited==pid,"cloud worker wait failed")
  local signal=bit.band(tonumber(status[0]),127)
  local code=bit.rshift(tonumber(status[0]),8)
  local result=work..".result.part"
  if lfs.symlinkattributes(result,"mode")=="file" then
   local f=assert(io.open(result,"rb"));local s=f:read(262145);f:close()
   if signal==0 and code==0 and s and #s<=262144 then return s end
  end
  return json.encode({ok=false,error=signal~=0 and "worker signal "..signal or "worker exit "..code,phase=Cloud.lastPhase(work)})
 end)
 if fd>=0 then ffi.C.close(fd)end
 if lfs.symlinkattributes(input,"mode")=="file" then os.remove(input)end
 if not ok then return json.encode({ok=false,error=tostring(out):sub(1,2048),phase=Cloud.lastPhase(work)})end
 return out
end
return M
