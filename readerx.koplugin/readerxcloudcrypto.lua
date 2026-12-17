-- Versioned streaming authenticated encryption using KOReader's libcrypto.
-- RXCB0001 || salt(16) || nonce(12) || ciphertext || GCM tag(16).
-- Header and original archive filename are authenticated as AAD.
-- Declare only stable opaque-pointer C APIs. Older KOReader releases may
-- lack ffi/crypto_h; Turbo can also have its own typedefs in the same VM.
local ffi=require("ffi")
local lfs=require("libs/libkoreader-lfs")
pcall(ffi.cdef,"int chmod(const char *path, unsigned int mode);")
ffi.cdef[[
const void *EVP_sha256(void);
int PKCS5_PBKDF2_HMAC(const char *, int, const unsigned char *, int, int, const void *, int, unsigned char *);
int RAND_bytes(unsigned char *, int);
const void *EVP_aes_256_gcm(void);
void *EVP_CIPHER_CTX_new(void);
void EVP_CIPHER_CTX_free(void *);
int EVP_CipherInit_ex(void *, const void *, void *, const unsigned char *, const unsigned char *, int);
int EVP_CipherUpdate(void *, unsigned char *, int *, const unsigned char *, int);
int EVP_CipherFinal_ex(void *, unsigned char *, int *);
int EVP_CIPHER_CTX_ctrl(void *, int, int, void *);
]]
local M={MAX=2*1024*1024*1024+64*1024*1024,ITERATIONS=600000}
local MAGIC="RXCB0001"
local lib,backend,failure
local symbols={"EVP_sha256","PKCS5_PBKDF2_HMAC","RAND_bytes","EVP_aes_256_gcm",
 "EVP_CIPHER_CTX_new","EVP_CIPHER_CTX_free","EVP_CipherInit_ex","EVP_CipherUpdate","EVP_CipherFinal_ex","EVP_CIPHER_CTX_ctrl"}
local function hex(s)return (s:gsub(".",function(c)return string.format("%02x",c:byte())end))end
-- Small known-answer tests, not the expensive per-archive derivation.
-- No files, network, user password or global crypto state is modified.
local function probe(candidate)
 for _,name in ipairs(symbols)do assert(candidate[name]~=nil,"missing "..name)end
 local md,cipher=candidate.EVP_sha256(),candidate.EVP_aes_256_gcm()
 assert(md~=nil and cipher~=nil,"SHA-256 or AES-256-GCM unavailable")
 local derived=ffi.new("unsigned char[32]")
 assert(candidate.PKCS5_PBKDF2_HMAC("password",8,"salt",4,1,md,32,derived)==1,"PBKDF2 self-test failed")
 assert(hex(ffi.string(derived,32))=="120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b","PBKDF2 incorrect result")
 ffi.fill(derived,32,0)
 local random_bytes=ffi.new("unsigned char[16]")
 assert(candidate.RAND_bytes(random_bytes,16)==1,"secure random unavailable")
 local zero=ffi.new("unsigned char[32]");local iv=ffi.new("unsigned char[12]")
 local tag=ffi.new("unsigned char[16]");local out=ffi.new("unsigned char[64]");local n=ffi.new("int[1]")
 local ciphertext
 local function check(encrypt,bad)
  local ctx=candidate.EVP_CIPHER_CTX_new();assert(ctx~=nil,"cipher allocation failed")
  local ok,err=pcall(function()
   assert(candidate.EVP_CipherInit_ex(ctx,cipher,nil,zero,iv,encrypt and 1 or 0)==1,"GCM init failed")
   if encrypt then
    assert(candidate.EVP_CipherUpdate(ctx,out,n,zero,16)==1 and n[0]==16,"GCM encryption failed")
    ciphertext=ffi.string(out,16)
    assert(hex(ciphertext)=="cea7403d4d606b6e074ec5d3baf39d18","GCM incorrect ciphertext")
    assert(candidate.EVP_CipherFinal_ex(ctx,out,n)==1 and n[0]==0,"GCM final failed")
    assert(candidate.EVP_CIPHER_CTX_ctrl(ctx,0x10,16,tag)==1,"GCM tag failed")
    assert(hex(ffi.string(tag,16))=="d0d1c8a799996bf0265b98b5d48ab919","GCM incorrect tag")
   else
    assert(candidate.EVP_CipherUpdate(ctx,out,n,ciphertext,16)==1 and n[0]==16,"GCM decryption failed")
    assert(ffi.string(out,16)==string.rep("\0",16),"GCM incorrect plaintext")
    if bad then tag[0]=(tag[0]+1)%256 end
    assert(candidate.EVP_CIPHER_CTX_ctrl(ctx,0x11,16,tag)==1,"GCM tag setup failed")
    local rc=candidate.EVP_CipherFinal_ex(ctx,out,n)
    assert(bad and rc~=1 or not bad and rc==1,"GCM authentication self-test failed")
   end
  end)
  candidate.EVP_CIPHER_CTX_free(ctx)
  if not ok then error(err,0)end
 end
 check(true);check(false);check(false,true)
end
local function choose()
 local errors={}
 local function attempt(label,load)
  local ok,candidate=pcall(load)
  if ok then
   local verified,err=pcall(probe,candidate)
   if verified then lib,backend=candidate,label;return true end
   errors[#errors+1]=label..": "..tostring(err)
  else errors[#errors+1]=label..": "..tostring(candidate) end
 end
 -- Native loader understands Android's monolithic library and platform paths.
 if type(ffi.loadlib)=="function" then
  if attempt("KOReader crypto",function()return ffi.loadlib("crypto","57")end)then return end
  if attempt("KOReader unversioned crypto",function()return ffi.loadlib("crypto",nil)end)then return end
 end
 -- Alternate installed ABI versions, without copying foreign binaries to
 -- Kindle or changing KOReader files. Never mix functions from two handles.
 local dirs={lfs.currentdir().."/libs"}
 if os.getenv("IS_ANDROID") then
  local ok,a=pcall(require,"android")
  if ok and type(a.nativeLibraryDir)=="string"then dirs[#dirs+1]=a.nativeLibraryDir end
 end
 for _,dir in ipairs(dirs)do
  local names={}
  if lfs.attributes(dir,"mode")=="directory"then
   pcall(function()for name in lfs.dir(dir)do
    if name=="libcrypto.so" or name:match("^libcrypto%.so%.[0-9.]+$") or name=="libkoreader-monolibtic.so"then names[#names+1]=name end
   end end)
  end
  table.sort(names)
  for i=1,math.min(#names,12)do
   local name=names[i]
   if attempt(name,function()return ffi.load(dir.."/"..name)end)then return end
  end
 end
 -- Official OpenSSL ABIs, when supplied by the operating system.
 for _,name in ipairs{"libcrypto.so.3","libcrypto.so.1.1","libcrypto.so.1.0.0"}do
  if attempt(name,function()return ffi.load(name)end)then return end
 end
 failure=ffi.os.."/"..ffi.arch.."\n"..table.concat(errors,"\n")
end
function M.available()
 if not lib and not failure then
  local ok,err=pcall(choose)
  if not ok then failure=ffi.os.."/"..ffi.arch.."\n"..tostring(err)end
 end
 if lib then return true,backend end
 return false,failure or "No compatible AES-GCM backend"
end
local function random(n)
 local b=ffi.new("unsigned char[?]",n)
 assert(lib.RAND_bytes(b,n)==1,"secure random unavailable")
 return ffi.string(b,n)
end
function M.validPassword(p) return type(p)=="string" and #p>=12 and #p<=1024 and not p:find("%z") end
function M.transform(input,output,password,name,encrypt,progress)
 local available,reason=M.available();assert(available,reason)
 assert(M.validPassword(password),"encryption password must contain at least 12 bytes")
 assert(type(name)=="string" and #name<=128,"invalid archive name")
 local a=lfs.symlinkattributes(input);assert(a and a.mode=="file" and a.size>0 and a.size<=M.MAX+52,"invalid input archive")
 assert(not lfs.symlinkattributes(output),"temporary file already exists")
 local fi,fo,ctx,key
 local ok,err=pcall(function()
  fi=assert(io.open(input,"rb"))
  local header,salt,nonce,remain
  if encrypt then
   assert(a.size<=M.MAX,"archive too large")
   salt=random(16);nonce=random(12);header=MAGIC..salt..nonce;remain=a.size
  else
   header=assert(fi:read(36));assert(#header==36 and header:sub(1,8)==MAGIC and a.size>52,"unsupported encrypted archive")
   salt=header:sub(9,24);nonce=header:sub(25,36);remain=a.size-52
  end
  local total=remain
  if progress then progress(0,total) end
  key=ffi.new("unsigned char[32]")
  assert(lib.PKCS5_PBKDF2_HMAC(password,#password,salt,#salt,M.ITERATIONS,lib.EVP_sha256(),32,key)==1,"key derivation failed")
  ctx=lib.EVP_CIPHER_CTX_new();assert(ctx~=nil,"cipher allocation failed")
  assert(lib.EVP_CipherInit_ex(ctx,lib.EVP_aes_256_gcm(),nil,key,nonce,encrypt and 1 or 0)==1,"cipher initialization failed")
  local n=ffi.new("int[1]");local buf=ffi.new("unsigned char[65552]")
  local aad=header..name
  assert(lib.EVP_CipherUpdate(ctx,nil,n,aad,#aad)==1,"header authentication failed")
  fo=assert(io.open(output,"wb"))
  pcall(ffi.C.chmod,output,384)
  if encrypt then assert(fo:write(header)) end
  while remain>0 do
   local count=math.min(65536,remain);local b=fi:read(count)
   assert(b and #b==count,"archive truncated");remain=remain-count
   assert(lib.EVP_CipherUpdate(ctx,buf,n,b,#b)==1,"cipher update failed")
   if n[0]>0 then assert(fo:write(ffi.string(buf,n[0]))) end
   if progress then progress(total-remain,total) end
  end
  if not encrypt then
   local tag=fi:read(16);assert(tag and #tag==16,"missing authentication tag")
   local tagbuf=ffi.new("unsigned char[16]");ffi.copy(tagbuf,tag,16)
   assert(lib.EVP_CIPHER_CTX_ctrl(ctx,0x11,16,tagbuf)==1,"invalid authentication tag")
  end
  assert(fi:read(1)==nil,"archive changed while processing")
  assert(lib.EVP_CipherFinal_ex(ctx,buf,n)==1,"wrong encryption password or damaged archive")
  if n[0]>0 then assert(fo:write(ffi.string(buf,n[0]))) end
  if encrypt then
   local tag=ffi.new("unsigned char[16]")
   assert(lib.EVP_CIPHER_CTX_ctrl(ctx,0x10,16,tag)==1,"cannot obtain authentication tag")
   assert(fo:write(ffi.string(tag,16)))
  end
  assert(fo:close());fo=nil
 end)
 if fi then fi:close() end;if fo then fo:close() end
 if ctx~=nil then lib.EVP_CIPHER_CTX_free(ctx) end
 if key then ffi.fill(key,32,0) end
 if not ok then os.remove(output);error(err,0) end
 return true
end
return M
