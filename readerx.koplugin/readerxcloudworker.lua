-- Kindle's user storage may not permit writes through an already unlinked
-- file descriptor. Use a kernel-local anonymous socket for all request
-- bytes instead. No request file, argv secret, environment secret, or
-- dependence on the filesystem's unlink semantics.
local ffi=require("ffi")
local bit=require("bit")
local lfs=require("libs/libkoreader-lfs")
local json=require("json")
require("ffi/posix_h")
pcall(ffi.cdef,"int socketpair(int domain, int type, int protocol, int sv[2]);")
local C=ffi.C
local M={}
local source=debug.getinfo(1,"S").source:sub(2)
if source:sub(1,1)~="/"then source=lfs.currentdir().."/"..source end
local script=assert(source:match("^(.*)/[^/]+$")).."/readerxcloudworker_entry.lua"
local function fail(message,errno)
 error(message.." (errno "..tostring(errno or ffi.errno())..")",0)
end
function M.run(Cloud,task,work,launcher)
 Cloud.phase(work,"worker startup")
 local fd=ffi.new("int[2]",{-1,-1})
 local pid,reaped
 local function close(i)
  if fd[i]>=0 then C.close(fd[i]);fd[i]=-1 end
 end
 local function wait()
  local status=ffi.new("int[1]")
  local waited
  repeat waited=C.waitpid(pid,status,0) until waited>=0 or ffi.errno()~=C.EINTR
  if waited~=pid then fail("cloud worker wait failed")end
  reaped=true
  return bit.band(tonumber(status[0]),127),bit.rshift(tonumber(status[0]),8)
 end
 local ok,out=pcall(function()
  assert(ffi.os=="Linux","isolated cloud worker requires Linux")
  local encoded=json.encode(task)
  assert(#encoded<=32768,"cloud request too large")
  local args=launcher or {lfs.currentdir().."/luajit","-l","setupkoenv",script,work}
  local argv=ffi.new("char *[?]",#args+1)
  for i,s in ipairs(args)do argv[i-1]=ffi.cast("char *",s)end
  -- Linux AF_UNIX=1, SOCK_STREAM=1, MSG_NOSIGNAL=0x4000.
  -- No listening socket/address and no filesystem entry are created.
  if C.socketpair(C.AF_UNIX,1,0,fd)~=0 then fail("cloud worker socketpair failed")end
  pid=C.fork()
  if pid==0 then
   -- Keep the Trapper's process group so cancellation kills both children.
   C.close(fd[0])
   if C.dup2(fd[1],0)<0 then C._exit(126)end
   if fd[1]~=0 then C.close(fd[1])end
   local null=C.open("/dev/null",C.O_WRONLY)
   if null>=0 then C.dup2(null,1);C.dup2(null,2);if null>2 then C.close(null)end end
   C.execvp(args[1],argv);C._exit(127)
  end
  if pid<0 then fail("cloud worker fork failed")end
  close(1)
  local off,write_error=0,nil
  while off<#encoded do
   local n=tonumber(C.send(fd[0],encoded:sub(off+1),#encoded-off,0x4000))
   if n>0 then off=off+n
   elseif n<0 and ffi.errno()==C.EINTR then -- interrupted before writing; retry
   else write_error=n<0 and ffi.errno() or C.EPIPE;break end
  end
  -- EOF lets the worker finish its bounded stdin read.
  close(0)
  local signal,code=wait()
  if signal~=0 or code~=0 then
   return json.encode({ok=false,error=signal~=0 and "worker signal "..signal or "worker exit "..code,phase=Cloud.lastPhase(work)})
  end
  if write_error then fail("cloud worker IPC send failed",write_error)end
  local result=work..".result.part"
  if lfs.symlinkattributes(result,"mode")=="file" then
   local f=assert(io.open(result,"rb"));local s=f:read(262145);f:close()
   if s and #s<=262144 then return s end
  end
  return json.encode({ok=false,error="worker exited without result",phase=Cloud.lastPhase(work)})
 end)
 close(0);close(1)
 -- Even an unexpected Lua/FFI error must release descriptors and reap
 -- a started child. Trapper still owns external cancellation.
 if pid and pid>0 and not reaped then pcall(wait)end
 if not ok then return json.encode({ok=false,error=tostring(out):sub(1,2048),phase=Cloud.lastPhase(work)})end
 return out
end
return M
