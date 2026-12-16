-- Read-only HTTPS transport for the indexed network library. No redirect,
-- shell, remote write or automatic reuse of another service's credentials.
local M={MAX_FILE=256*1024*1024,MAX_LIST=4*1024*1024}
local function encode(s)return (s:gsub("[^A-Za-z0-9._~%-/]",function(c)return string.format("%%%02X",c:byte())end))end
local function decode(s)
 assert(not (s:gsub("%%%x%x","")):find("%%"),"invalid URL escape")
 return (s:gsub("%%(%x%x)",function(x)local b=tonumber(x,16);assert(b~=47 and b~=92,"encoded separator");return string.char(b)end))
end
function M.relative(s,empty)
 assert(type(s)=="string" and #s<=4096 and not s:find("[%z%c\\]") and s:sub(1,1)~="/" and not s:find("//",1,true),"invalid relative book path")
 assert(empty or s~="","empty book path")
 assert(s=="" or s:sub(-1)~="/","trailing separator")
 for p in s:gmatch("[^/]+")do assert(p~="." and p~=".." and #p<=255,"invalid path segment")end
 return s
end
function M.config(url,user)
 assert(type(url)=="string" and #url<=4096 and not url:find("[%z%c\\?#]"),"HTTPS collection URL required")
 local authority,p=url:match("^https://([^/]+)(/.*)$")
 if not authority then authority=url:match("^https://([^/]+)$");p="/"end
 assert(authority,"HTTPS collection URL required")
 local host,port=authority:match("^([%w%.%-]+):(%d+)$")
 host=host or authority:match("^([%w%.%-]+)$")
 assert(host and host:find("%.") and not host:match("^%d+%.%d+%.%d+%.%d+$"),"use a DNS hostname")
 assert(not port or tonumber(port)>=1 and tonumber(port)<=65535,"invalid port")
 p=decode(p:sub(2):gsub("/$",""));M.relative(p,true)
 assert(type(user)=="string" and #user<=256 and not user:find("[%c:]"),"invalid username")
 local prefix="/"..(p~="" and p.."/" or "")
 return {url="https://"..authority:lower()..encode(prefix),host=host:lower(),authority=authority:lower(),prefix=prefix,user=user}
end
function M.request(c,password,method,relative,folder,body,sink,limit)
 assert(method=="GET" or method=="PROPFIND","read-only storage")
 M.relative(relative,true)
 assert(type(password)=="string" and #password<=2048 and not password:find("[%z\r\n]"),"invalid password")
 local https=require("ssl.https");local http=require("socket.http");assert(not http.PROXY,"HTTP proxy unsupported")
 local old=https.TIMEOUT;https.TIMEOUT=25
 local chunks,n={},0;local deadline=os.time()+900
 local ok,a,code,headers=pcall(function()
  local tcp=https.tcp{verify="peer",cafile=require("readerxupdater").caFile(),protocol="any",options={"all","no_sslv2","no_sslv3","no_tlsv1","no_tlsv1_1"}}
  local h={["Accept-Encoding"]="identity",["User-Agent"]="LibraryX/2.1"}
  if method=="PROPFIND"then h.Depth="1";h["Content-Type"]="application/xml";h["Content-Length"]=#body end
  return http.request{url=c.url..encode(relative)..(folder and relative~="" and "/" or ""),method=method,redirect=false,user=c.user~="" and c.user or nil,password=password,headers=h,
   create=function()
    local conn=tcp();local connect=conn.connect
    conn.connect=function(self,host,port)
     assert(host:lower()==c.host,"unexpected TLS host")
     local connected,err=connect(self,host,port)
     if not connected then self:close();return nil,err end
     local cert=assert(self:getpeercertificate());local san=cert:extensions()["2.5.29.17"];local valid=false
     for _,name in ipairs(san and san.dNSName or {})do
      name=name:lower()
      if name==c.host or (name:sub(1,2)=="*." and c.host:match("^[^.]+%.(.+)$")==name:sub(3))then valid=true;break end
     end
     if not valid then self:close();error("TLS hostname mismatch")end
     return connected
    end
    return conn
   end,
   source=body and require("ltn12").source.string(body) or nil,
   sink=function(b,err)
    assert(os.time()<=deadline,"network operation timed out")
    if b then n=n+#b;assert(n<=limit,"response size limit")end
    if sink then return sink(b,err)end
    if b then chunks[#chunks+1]=b end;return 1
   end}
 end)
 https.TIMEOUT=old
 assert(ok and a and tonumber(code),"HTTPS connection or response verification failed")
 code=tonumber(code)
 assert(code==(method=="PROPFIND" and 207 or 200),"HTTP "..code)
 return table.concat(chunks),headers,n
end
local function children(n,key)
 local r={};for _,v in ipairs(n and n.children or {})do if v.name==key then r[#r+1]=v end end;return r
end
local function child(n,k)return children(n,k)[1]end
local function value(n,k)
 local x=child(n,k);local out={}
 for _,v in ipairs(x and x.parts or {})do if type(v)=="string"then out[#out+1]=v end end
 return table.concat(out):match("^%s*(.-)%s*$")
end
function M.parse(c,relative,xml)
 local root=assert(require("libraryxmetadata").xml(xml))
 local ms=assert(child(root,"multistatus"),"invalid WebDAV multistatus")
 local base=c.prefix..(relative~="" and relative.."/" or "")
 local out,seen={},{}
 local have_self=false
 for _,response in ipairs(children(ms,"response"))do
  local href=value(response,"href")
  assert(href~="","missing WebDAV href")
  if href:match("^https://")then
   local authority,p=href:match("^https://([^/]+)(/.*)$")
   assert(authority and authority:lower()==c.authority,"cross-host WebDAV href");href=p
  end
  assert(href:sub(1,1)=="/" and not href:find("[?#]"),"unsupported WebDAV href")
  href=decode(href)
  local plain=href:gsub("/$","")
  if plain==base:gsub("/$","")then have_self=true
  else
   assert(href:sub(1,#base)==base,"WebDAV href outside collection")
   local name=href:sub(#base+1):gsub("/$","")
   assert(not name:find("/",1,true),"unexpected nested WebDAV href")
   M.relative(name)
   local prop
   for _,ps in ipairs(children(response,"propstat"))do
    if value(ps,"status"):match("^HTTP/%d[%d.]* 200 ")then prop=child(ps,"prop");if prop then break end end
   end
   assert(prop and child(prop,"resourcetype"),"WebDAV property request failed")
   local isdir=child(child(prop,"resourcetype"),"collection")~=nil
   local size=tonumber(value(prop,"getcontentlength"))
   local object=relative=="" and name or relative.."/"..name
   assert(not seen[object],"duplicate WebDAV href");seen[object]=true
   out[#out+1]={object=object,name=name,folder=isdir,size=size,etag=value(prop,"getetag"),modified=value(prop,"getlastmodified")}
  end
 end
 assert(have_self,"WebDAV collection response missing")
 return out
end
function M.list(c,password,relative)
 local body='<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:getcontentlength/><d:getetag/><d:getlastmodified/></d:prop></d:propfind>'
 return M.parse(c,relative,M.request(c,password,"PROPFIND",relative,true,body,nil,M.MAX_LIST))
end
return M
