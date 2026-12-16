-- Versioned streaming authenticated encryption using KOReader's libcrypto.
-- RXCB0001 || salt(16) || nonce(12) || ciphertext || GCM tag(16).
-- Header and original archive filename are authenticated as AAD.
local ffi=require("ffi")
require("ffi/crypto_h")
pcall(ffi.cdef,"int chmod(const char *path, unsigned int mode);")
ffi.cdef[[
typedef struct env_md_st EVP_MD;
const EVP_MD *EVP_sha256(void);
int PKCS5_PBKDF2_HMAC(const char *, int, const unsigned char *, int, int, const EVP_MD *, int, unsigned char *);
int RAND_bytes(unsigned char *, int);
const EVP_CIPHER *EVP_aes_256_gcm(void);
int EVP_CipherInit_ex(EVP_CIPHER_CTX *, const EVP_CIPHER *, ENGINE *, const unsigned char *, const unsigned char *, int);
int EVP_CipherUpdate(EVP_CIPHER_CTX *, unsigned char *, int *, const unsigned char *, int);
int EVP_CipherFinal_ex(EVP_CIPHER_CTX *, unsigned char *, int *);
int EVP_CIPHER_CTX_ctrl(EVP_CIPHER_CTX *, int, int, void *);
]]
local lib=ffi.loadlib("crypto","57")
local lfs=require("libs/libkoreader-lfs")
local M={MAX=2*1024*1024*1024+64*1024*1024,ITERATIONS=600000}
local MAGIC="RXCB0001"
local function random(n)
 local b=ffi.new("unsigned char[?]",n)
 assert(lib.RAND_bytes(b,n)==1,"secure random unavailable")
 return ffi.string(b,n)
end
function M.validPassword(p) return type(p)=="string" and #p>=12 and #p<=1024 and not p:find("%z") end
function M.available()
 return pcall(function() assert(lib.EVP_aes_256_gcm()~=nil and lib.EVP_sha256()~=nil) end)
end
function M.transform(input,output,password,name,encrypt)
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
