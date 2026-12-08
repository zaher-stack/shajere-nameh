package ir.bagzadeh.baneh;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.EditText;
import android.widget.LinearLayout;

public class MainActivity extends Activity {

    private WebView web;
    private SharedPreferences prefs;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        prefs = getSharedPreferences("cfg", MODE_PRIVATE);
        web = new WebView(this);
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setUseWideViewPort(true);
        s.setLoadWithOverviewMode(true);
        s.setSupportZoom(false);
        web.setWebViewClient(new WebViewClient());
        web.setWebChromeClient(new WebChromeClient());
        setContentView(web);
        String url = prefs.getString("server", "");
        if (url.isEmpty()) {
            askUrl(true);
        } else {
            web.loadUrl(url);
        }
    }

    private void askUrl(final boolean first) {
        final EditText input = new EditText(this);
        input.setHint("https://shajere.example.ir");
        input.setText(prefs.getString("server", ""));
        input.setPadding(48, 32, 48, 16);
        LinearLayout pad = new LinearLayout(this);
        pad.setOrientation(LinearLayout.VERTICAL);
        pad.addView(input, new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT));
        AlertDialog.Builder b = new AlertDialog.Builder(this);
        b.setTitle("آدرس سرور شجره‌نامه");
        b.setMessage("آدرس برنامه را که مدیر خانواده اعلام کرده وارد کنید.");
        b.setView(pad);
        b.setCancelable(!first);
        b.setPositiveButton("ذخیره و ورود", new DialogInterface.OnClickListener() {
            @Override
            public void onClick(DialogInterface d, int w) {
                String u = input.getText().toString().trim();
                if (!u.isEmpty()) {
                    if (!u.startsWith("http://") && !u.startsWith("https://")) {
                        u = "https://" + u;
                    }
                    prefs.edit().putString("server", u).apply();
                    web.loadUrl(u);
                } else if (first) {
                    askUrl(true);
                }
            }
        });
        b.setNegativeButton("خروج", new DialogInterface.OnClickListener() {
            @Override
            public void onClick(DialogInterface d, int w) {
                if (first) {
                    finish();
                }
            }
        });
        b.show();
    }

    @Override
    public void onBackPressed() {
        if (web.canGoBack()) {
            web.goBack();
        } else {
            super.onBackPressed();
        }
    }
}
