-- Android-specific bridges. Use public Android calls, never shell/root.
local M={}
local function android() return require("android") end
function M.isOnyx()
    local a=android();local p=a.prop or {}
    return tostring(p.manufacturer):lower()=="onyx" or tostring(p.brand):lower()=="onyx"
end
-- Catch Java exceptions *inside* JNI.context, so the launcher always detaches.
local function context(fn)
    local a=android()
    local good,result,why=pcall(function()
        return a.jni:context(a.app.activity.vm,function(jni)
            local e=jni.env;local j=e[0]
            local refs={}
            local function clear()
                if j.ExceptionCheck(e)~=0 then j.ExceptionClear(e);return true end
                return false
            end
            local function check(v)
                assert(not clear(),"Android denied or rejected the call")
                assert(v~=nil,"Android method/object unavailable")
                return v
            end
            local function ref(v) v=check(v);refs[#refs+1]=v;return v end
            local h={env=e,j=j,check=check,ref=ref,activity=a.app.activity.clazz}
            function h:method(obj,name,sig)
                local cls=ref(j.GetObjectClass(e,obj))
                return check(j.GetMethodID(e,cls,name,sig))
            end
            function h:str(s) return ref(j.NewStringUTF(e,s)) end
            local ok,v=pcall(fn,h)
            clear()
            for i=#refs,1,-1 do j.DeleteLocalRef(e,refs[i]) end
            if ok then return v end
            return nil,tostring(v)
        end)
    end)
    if good then return result,why end
    return nil,tostring(result)
end
local function intent(action,broadcast)
    return context(function(h)
        local j,e=h.j,h.env
        local cls=h.ref(j.FindClass(e,"android/content/Intent"))
        local ctor=h.check(j.GetMethodID(e,cls,"<init>","(Ljava/lang/String;)V"))
        local obj=h.ref(j.NewObject(e,cls,ctor,h:str(action)))
        local method=h:method(h.activity,broadcast and "sendBroadcast" or "startActivity","(Landroid/content/Intent;)V")
        j.CallVoidMethod(e,h.activity,method,obj);h.check(true)
        return true
    end)
end
function M.showLight()
    if not M.isOnyx() then return false end
    -- Exact broadcast used by AlReaderX OnyxUtils.showSystemBrightnessDialog.
    return intent("action.show.brightness.dialog",true)
end
function M.openWifi()
    if tonumber(android().app.activity.sdkVersion)>=29 then
        local ok=intent("android.settings.panel.action.WIFI",false)
        if ok then return true end
    end
    local ok=pcall(android().openWifiSettings)
    return ok
end
function M.wifiConnected()
    local ok,connected,kind=pcall(android().getNetworkInfo)
    return ok and tonumber(connected)==1 and tonumber(kind)==1
end
-- Only request direct radio control when the installed APK actually has
-- CHANGE_WIFI_STATE. Android 10+ may still return false (target SDK policy).
-- Optional small app authorized by the user. ContentProvider verifies
-- KOReader's binder UID and its approved signing certificate.
local function helper(command)
    return context(function(h)
        local j,e=h.j,h.env
        local uriClass=h.ref(j.FindClass(e,"android/net/Uri"))
        local parse=h.check(j.GetStaticMethodID(e,uriClass,"parse","(Ljava/lang/String;)Landroid/net/Uri;"))
        local uri=h.ref(j.CallStaticObjectMethod(e,uriClass,parse,h:str("content://org.readerx.wifibridge.control")))
        local resolver=h.ref(j.CallObjectMethod(e,h.activity,h:method(h.activity,"getContentResolver","()Landroid/content/ContentResolver;")))
        local mid=h:method(resolver,"call","(Landroid/net/Uri;Ljava/lang/String;Ljava/lang/String;Landroid/os/Bundle;)Landroid/os/Bundle;")
        local null=require("ffi").cast("jobject",nil)
        local result=h.ref(j.CallObjectMethod(e,resolver,mid,uri,h:str(command),null,null))
        local get=h:method(result,"getBoolean","(Ljava/lang/String;)Z")
        local function flag(name)
            local value=j.CallBooleanMethod(e,result,get,h:str(name));h.check(true);return value~=0
        end
        return {available=flag("available"),authorized=flag("authorized"),accepted=flag("accepted"),
            enabled=flag("enabled"),state_known=flag("state_known")}
    end)
end
function M.bridgeStatus() return helper("state") end
local function nativeWifiEnabled()
    return context(function(h)
        local j,e=h.j,h.env
        local app=h.ref(j.CallObjectMethod(e,h.activity,h:method(h.activity,"getApplicationContext","()Landroid/content/Context;")))
        local wifi=h.ref(j.CallObjectMethod(e,app,h:method(app,"getSystemService","(Ljava/lang/String;)Ljava/lang/Object;"),h:str("wifi")))
        local result=j.CallBooleanMethod(e,wifi,h:method(wifi,"isWifiEnabled","()Z"));h.check(true)
        return result~=0
    end)
end
local function nativeSetWifi(enabled)
    local ffi=require("ffi")
    return context(function(h)
        local j,e=h.j,h.env
        local permission=h:str("android.permission.CHANGE_WIFI_STATE")
        if tonumber(android().app.activity.sdkVersion)>=23 then
            local mid=h:method(h.activity,"checkSelfPermission","(Ljava/lang/String;)I")
            local p=j.CallIntMethod(e,h.activity,mid,permission);h.check(true)
            if p~=0 then return false end
        end
        local app=h.ref(j.CallObjectMethod(e,h.activity,h:method(h.activity,"getApplicationContext","()Landroid/content/Context;")))
        local wifi=h.ref(j.CallObjectMethod(e,app,h:method(app,"getSystemService","(Ljava/lang/String;)Ljava/lang/Object;"),h:str("wifi")))
        local mid=h:method(wifi,"setWifiEnabled","(Z)Z")
        local result=j.CallBooleanMethod(e,wifi,mid,ffi.new("int",enabled and 1 or 0));h.check(true)
        return result~=0
    end)
end
function M.wifiEnabled()
    -- The ordinary KOReader APK can lack ACCESS_WIFI_STATE; Android
    -- implementations may return false rather than throw. Prefer the
    -- authorized provider's actual radio state when it is available.
    local h=helper("state")
    if h and h.authorized and h.state_known then return h.enabled end
    return nativeWifiEnabled()
end
function M.setWifi(enabled)
    if nativeSetWifi(enabled)==true then return true end
    local h=helper(enabled and "on" or "off")
    return h and h.authorized and h.accepted or false
end
return M
