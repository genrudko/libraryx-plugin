package org.readerx.wifibridge;
import android.app.Activity;
import android.os.Bundle;
import android.graphics.Color;
import android.view.Gravity;
import android.widget.*;

public final class MainActivity extends Activity {
    private boolean ru(){return java.util.Locale.getDefault().getLanguage().equals("ru");}
    private String tr(String r,String e){return ru()?r:e;}
    @Override public void onCreate(Bundle b){super.onCreate(b);render();}
    private void render(){
        LinearLayout l=new LinearLayout(this);l.setOrientation(LinearLayout.VERTICAL);
        int p=(int)(24*getResources().getDisplayMetrics().density);l.setPadding(p,p,p,p);
        l.setBackgroundColor(Color.WHITE);
        TextView title=new TextView(this);title.setText("ReaderX Wi-Fi Bridge");title.setTextSize(24);title.setTextColor(Color.BLACK);l.addView(title);
        TextView info=new TextView(this);info.setTextColor(Color.BLACK);info.setTextSize(17);
        info.setText(tr("Разрешает только установленному KOReader включать и выключать Wi-Fi. Не имеет доступа к интернету, книгам или паролям. Не требует root. Можно отключить разрешение в любой момент.\n\nAndroid 10 и новее ограничивает управление Wi-Fi для приложений с новым target SDK; этот небольшой помощник использует предусмотренный Android режим совместимости API 28.",
            "Allows only the installed KOReader to turn Wi-Fi on and off. No internet, books, or passwords access; no root. Revoke authorization at any time.\n\nAndroid 10+ restricts Wi-Fi toggling for newer target SDKs. This small helper uses the supported API 28 compatibility behavior."));
        l.addView(info);
        Switch permit=new Switch(this);permit.setText(tr("Разрешить управление Wi-Fi для KOReader","Authorize Wi-Fi control for KOReader"));
        permit.setTextColor(Color.BLACK);permit.setChecked(Authorization.approved(this));permit.setEnabled(Authorization.signer(this)!=null);
        permit.setOnCheckedChangeListener((v,checked)->Authorization.set(this,checked));l.addView(permit);
        TextView status=new TextView(this);status.setTextColor(Color.BLACK);
        status.setText(Authorization.signer(this)==null?tr("KOReader не установлен.","KOReader not installed."):tr("Разрешение привязано к подписи установленного KOReader.","Authorization is bound to the installed KOReader signing certificate."));
        l.addView(status);
        ScrollView scroll=new ScrollView(this);scroll.addView(l);setContentView(scroll);
    }
}
