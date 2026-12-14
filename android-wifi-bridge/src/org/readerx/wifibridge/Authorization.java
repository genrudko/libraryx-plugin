package org.readerx.wifibridge;
import android.content.Context;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.Signature;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Collections;

final class Authorization {
    static final String CLIENT = "org.koreader.launcher";
    static final String PREFS = "authorization";
    static final String KEY = "approved_signer";
    static String signer(Context c) {
        try {
            PackageInfo p = c.getPackageManager().getPackageInfo(CLIENT, PackageManager.GET_SIGNATURES);
            ArrayList<String> ids = new ArrayList<>();
            for (Signature s : p.signatures) {
                byte[] h = MessageDigest.getInstance("SHA-256").digest(s.toByteArray());
                StringBuilder hex = new StringBuilder();
                for (byte b : h) hex.append(String.format(java.util.Locale.ROOT,"%02x",b & 255));
                ids.add(hex.toString());
            }
            Collections.sort(ids);
            return ids.isEmpty() ? null : android.text.TextUtils.join(":", ids);
        } catch (Exception e) { return null; }
    }
    static boolean approved(Context c) {
        String actual=signer(c);
        return actual!=null && actual.equals(c.getSharedPreferences(PREFS,0).getString(KEY,""));
    }
    static void set(Context c, boolean enable) {
        String actual=enable?signer(c):null;
        c.getSharedPreferences(PREFS,0).edit().putString(KEY,actual==null?"":actual).commit();
    }
}
