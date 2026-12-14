package org.readerx.wifibridge;
import android.content.*;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.net.Uri;
import android.net.wifi.WifiManager;
import android.os.*;

public final class WifiProvider extends ContentProvider {
    @Override public boolean onCreate(){return true;}
    @Override public Bundle call(String method, String arg, Bundle extras) {
        Context c=getContext();
        // Binder verifies calling package ownership. Check actual UID too.
        if (!Authorization.CLIENT.equals(getCallingPackage()))
            throw new SecurityException("Only the installed KOReader may use ReaderX Wi-Fi Bridge");
        try {
            if (c.getPackageManager().getApplicationInfo(Authorization.CLIENT,0).uid!=Binder.getCallingUid())
                throw new SecurityException("KOReader UID mismatch");
        } catch(PackageManager.NameNotFoundException e){throw new SecurityException("KOReader missing");}
        Bundle result=new Bundle();
        result.putBoolean("available",true);
        boolean allowed=Authorization.approved(c);
        result.putBoolean("authorized",allowed);
        if (!allowed) return result;
        if (!"state".equals(method) && !"on".equals(method) && !"off".equals(method))
            throw new IllegalArgumentException("Unknown command");
        long token=Binder.clearCallingIdentity();
        try {
            WifiManager wifi=(WifiManager)c.getApplicationContext().getSystemService(Context.WIFI_SERVICE);
            if(wifi==null) return result;
            if (!"state".equals(method)) result.putBoolean("accepted",wifi.setWifiEnabled("on".equals(method)));
            result.putBoolean("enabled",wifi.isWifiEnabled());
            result.putBoolean("state_known",true);
        } catch(SecurityException e){result.putBoolean("accepted",false);}
        finally { Binder.restoreCallingIdentity(token); }
        return result;
    }
    @Override public Cursor query(Uri u,String[] p,String s,String[] a,String o){throw new SecurityException("No data API");}
    @Override public String getType(Uri u){return null;}
    @Override public Uri insert(Uri u,ContentValues v){throw new SecurityException("No data API");}
    @Override public int delete(Uri u,String s,String[] a){throw new SecurityException("No data API");}
    @Override public int update(Uri u,ContentValues v,String s,String[] a){throw new SecurityException("No data API");}
}
