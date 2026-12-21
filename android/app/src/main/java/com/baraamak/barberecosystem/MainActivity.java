package com.baraamak.barberecosystem;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.BitmapFactory;
import android.util.Base64;
import java.io.OutputStream;
import android.net.Uri;
import android.os.Bundle;
import android.view.View;
import android.view.WindowInsets;
import android.webkit.CookieManager;
import android.webkit.GeolocationPermissions;
import android.webkit.PermissionRequest;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceError;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Button;
import android.view.Gravity;
import android.widget.Toast;

public final class MainActivity extends Activity {
    private static final String HOST = "baraamak.github.io";
    private static final String BASE = "https://" + HOST + "/barber-ecosystem/preview/";
    private static final int PICK_IMAGE = 10, GEO_PERMISSION = 11, SAVE_QR = 12;
    private static final int MAX_QR_BYTES = 2 * 1024 * 1024;
    private WebView web;
    private ValueCallback<Uri[]> fileCallback;
    private GeolocationPermissions.Callback geoCallback;
    private String geoOrigin;
    private LinearLayout offline;
    private String retryUrl = BASE+"auth.html";
    private byte[] pendingQr;

    private boolean isPlatform(Uri uri) {
        final String path = uri.getPath();
        return "https".equals(uri.getScheme()) && HOST.equals(uri.getHost()) &&
                uri.getUserInfo() == null && (uri.getPort() == -1 || uri.getPort() == 443) &&
                path != null && path.startsWith("/barber-ecosystem/preview/") &&
                !path.contains("..") && !path.contains("\\");
    }
    private boolean isEmbeddedPage(Uri uri) {
        if (!isPlatform(uri)) return false;
        String name = uri.getLastPathSegment();
        return "auth.html".equals(name) || "index.html".equals(name) ||
               "salon.html".equals(name) || "suppliers.html".equals(name) ||
               "overview.html".equals(name);
    }
    private void showOffline(Uri uri) {
        if (!isEmbeddedPage(uri)) return;
        retryUrl = uri.toString(); offline.setVisibility(View.VISIBLE);
    }
    private void saveQr(String url, String mime) {
        if (!isEmbeddedPage(Uri.parse(web.getUrl()==null?"":web.getUrl())) ||
                url == null || !url.startsWith("data:image/png;base64,") ||
                url.length() > MAX_QR_BYTES * 4 / 3 + 100 || pendingQr != null) return;
        try {
            byte[] bytes = Base64.decode(url.substring("data:image/png;base64,".length()), Base64.DEFAULT);
            if (bytes.length < 8 || bytes.length > MAX_QR_BYTES ||
                (bytes[0] & 255) != 137 || bytes[1] != 80 || bytes[2] != 78 || bytes[3] != 71 ||
                bytes[4] != 13 || bytes[5] != 10 || bytes[6] != 26 || bytes[7] != 10) return;
            BitmapFactory.Options bounds = new BitmapFactory.Options();
            bounds.inJustDecodeBounds = true; BitmapFactory.decodeByteArray(bytes,0,bytes.length,bounds);
            if (bounds.outWidth<=0 || bounds.outHeight<=0 || bounds.outWidth>2048 || bounds.outHeight>2048) return;
            pendingQr=bytes;
            Intent intent = new Intent(Intent.ACTION_CREATE_DOCUMENT);
            intent.addCategory(Intent.CATEGORY_OPENABLE); intent.setType("image/png");
            intent.putExtra(Intent.EXTRA_TITLE,"barber-qr.png");
            startActivityForResult(intent,SAVE_QR);
        } catch(Exception e) {
            pendingQr=null; Toast.makeText(this,"تعذر حفظ الصورة",Toast.LENGTH_SHORT).show();
        }
    }
    private void openExternal(Uri uri) {
        if (!"https".equals(uri.getScheme()) || uri.getHost() == null || uri.getUserInfo() != null) return;
        try { startActivity(new Intent(Intent.ACTION_VIEW, uri)); }
        catch (Exception ignored) { Toast.makeText(this, "لا يوجد متصفح مناسب", Toast.LENGTH_SHORT).show(); }
    }

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(Color.rgb(18,19,17));
        web = new WebView(this);
        web.setBackgroundColor(Color.rgb(18,19,17));
        root.addView(web, new FrameLayout.LayoutParams(-1,-1));
        offline = new LinearLayout(this);
        offline.setBackgroundColor(Color.rgb(18,19,17));
        offline.setOrientation(LinearLayout.VERTICAL); offline.setGravity(Gravity.CENTER);
        offline.setPadding(32,32,32,32); offline.setVisibility(View.GONE);
        TextView offlineTitle = new TextView(this);
        offlineTitle.setText("تعذر فتح التطبيق"); offlineTitle.setTextColor(Color.WHITE); offlineTitle.setTextSize(22);
        TextView offlineHelp = new TextView(this);
        offlineHelp.setText("تحقق من الإنترنت ثم أعد المحاولة. لا يتم حفظ حجوزات جديدة دون الاتصال.");
        offlineHelp.setTextColor(Color.LTGRAY); offlineHelp.setTextSize(15); offlineHelp.setGravity(Gravity.CENTER);
        Button retry = new Button(this); retry.setText("إعادة المحاولة");
        retry.setOnClickListener(v -> { offline.setVisibility(View.GONE); web.loadUrl(retryUrl); });
        offline.addView(offlineTitle); offline.addView(offlineHelp); offline.addView(retry);
        root.addView(offline,new FrameLayout.LayoutParams(-1,-1));
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            root.setOnApplyWindowInsetsListener((v, insets) -> {
                android.graphics.Insets bars = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                android.graphics.Insets ime = insets.getInsets(WindowInsets.Type.ime());
                v.setPadding(bars.left,bars.top,bars.right,Math.max(bars.bottom,ime.bottom));
                return insets;
            });
        } else root.setFitsSystemWindows(true);
        setContentView(root);
        WebView.setWebContentsDebuggingEnabled(false);
        WebSettings settings = web.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setAllowFileAccessFromFileURLs(false);
        settings.setAllowUniversalAccessFromFileURLs(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        settings.setSafeBrowsingEnabled(true);
        settings.setSupportMultipleWindows(false);
        settings.setJavaScriptCanOpenWindowsAutomatically(false);
        CookieManager.getInstance().setAcceptThirdPartyCookies(web,false);
        web.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                if (!request.isForMainFrame()) return !isPlatform(request.getUrl());
                Uri uri = request.getUrl();
                if (isEmbeddedPage(uri)) return false;
                if (request.hasGesture()) openExternal(uri);
                return true;
            }
            @Override public void onPageStarted(WebView view,String url,android.graphics.Bitmap favicon) {
                offline.setVisibility(View.GONE);
            }
            @Override public void onReceivedError(WebView view,WebResourceRequest req,WebResourceError error) {
                if(req.isForMainFrame()) showOffline(req.getUrl());
            }
            @Override public void onReceivedHttpError(WebView view,WebResourceRequest req,WebResourceResponse error) {
                if(req.isForMainFrame() && error.getStatusCode()>=500) showOffline(req.getUrl());
            }
        });
        web.setDownloadListener((url,userAgent,contentDisposition,mime,length)->saveQr(url,mime));
        web.setWebChromeClient(new WebChromeClient() {
            @Override public void onPermissionRequest(PermissionRequest request) { request.deny(); }
            @Override public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> callback, FileChooserParams params) {
                if (!isPlatform(Uri.parse(view.getUrl()==null?"":view.getUrl()))) { callback.onReceiveValue(null); return true; }
                if (fileCallback != null) fileCallback.onReceiveValue(null);
                fileCallback = callback;
                Intent chooser = new Intent(Intent.ACTION_OPEN_DOCUMENT);
                chooser.addCategory(Intent.CATEGORY_OPENABLE);
                chooser.setType("image/*");
                try { startActivityForResult(chooser,PICK_IMAGE); }
                catch (Exception e) { fileCallback.onReceiveValue(null); fileCallback=null; }
                return true;
            }
            @Override public void onGeolocationPermissionsShowPrompt(String origin, GeolocationPermissions.Callback callback) {
                if (!("https://"+HOST).equals(origin) || !isPlatform(Uri.parse(web.getUrl()==null?"":web.getUrl()))) { callback.invoke(origin,false,false); return; }
                if (checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION)==PackageManager.PERMISSION_GRANTED) { callback.invoke(origin,true,false); return; }
                if (geoCallback != null) geoCallback.invoke(geoOrigin,false,false);
                geoOrigin=origin; geoCallback=callback;
                requestPermissions(new String[]{Manifest.permission.ACCESS_FINE_LOCATION,Manifest.permission.ACCESS_COARSE_LOCATION},GEO_PERMISSION);
            }
        });
        // No untrusted Intent URLs, no JS bridge, no native payment or card handling.
        web.loadUrl(BASE+"auth.html?v=026");
    }
    @Override protected void onActivityResult(int requestCode,int resultCode,Intent data) {
        super.onActivityResult(requestCode,resultCode,data);
        if (requestCode==SAVE_QR) {
            byte[] bytes=pendingQr;pendingQr=null;
            Uri uri=resultCode==RESULT_OK && data!=null?data.getData():null;
            if (bytes!=null && uri!=null && "content".equals(uri.getScheme())) {
                try(OutputStream out=getContentResolver().openOutputStream(uri,"w")) {
                    if(out==null) throw new java.io.IOException("No output");
                    out.write(bytes); Toast.makeText(this,"تم حفظ رمز QR",Toast.LENGTH_SHORT).show();
                } catch(Exception e) { Toast.makeText(this,"تعذر حفظ رمز QR",Toast.LENGTH_SHORT).show(); }
            }
        }
        if (requestCode==PICK_IMAGE && fileCallback!=null) {
            Uri uri=resultCode==RESULT_OK && data!=null?data.getData():null;
            String mime=null; try { if(uri!=null && "content".equals(uri.getScheme())) mime=getContentResolver().getType(uri); } catch(Exception ignored) {}
            fileCallback.onReceiveValue(uri!=null && "content".equals(uri.getScheme()) && mime!=null && mime.startsWith("image/")?new Uri[]{uri}:null);
            fileCallback=null;
        }
    }
    @Override public void onRequestPermissionsResult(int requestCode,String[] permissions,int[] result) {
        super.onRequestPermissionsResult(requestCode,permissions,result);
        if (requestCode==GEO_PERMISSION && geoCallback!=null) {
            geoCallback.invoke(geoOrigin,checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION)==PackageManager.PERMISSION_GRANTED,false);
            geoCallback=null; geoOrigin=null;
        }
    }
    @Override public void onBackPressed() { if(web!=null && web.canGoBack()) web.goBack();else super.onBackPressed(); }
    @Override protected void onDestroy() {
        if(fileCallback!=null) fileCallback.onReceiveValue(null);
        if(geoCallback!=null) geoCallback.invoke(geoOrigin,false,false);
        pendingQr=null; if(web!=null) web.destroy();super.onDestroy();
    }
}
