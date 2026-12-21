package com.baraamak.barberecosystem;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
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
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.Toast;

public final class MainActivity extends Activity {
    private static final String HOST = "baraamak.github.io";
    private static final String BASE = "https://" + HOST + "/barber-ecosystem/preview/";
    private static final int PICK_IMAGE = 10, GEO_PERMISSION = 11;
    private WebView web;
    private ValueCallback<Uri[]> fileCallback;
    private GeolocationPermissions.Callback geoCallback;
    private String geoOrigin;

    private boolean isPlatform(Uri uri) {
        final String path = uri.getPath();
        return "https".equals(uri.getScheme()) && HOST.equals(uri.getHost()) &&
                uri.getUserInfo() == null && (uri.getPort() == -1 || uri.getPort() == 443) &&
                path != null && path.startsWith("/barber-ecosystem/preview/") &&
                !path.contains("..") && !path.contains("\\");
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
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            root.setOnApplyWindowInsetsListener((v, insets) -> {
                android.graphics.Insets bars = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                v.setPadding(bars.left,bars.top,bars.right,bars.bottom);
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
                if (isPlatform(uri) && !uri.getPath().endsWith("/admin.html")) return false;
                if (request.hasGesture()) openExternal(uri);
                return true;
            }
        });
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
        web.loadUrl(BASE+"auth.html");
    }
    @Override protected void onActivityResult(int requestCode,int resultCode,Intent data) {
        super.onActivityResult(requestCode,resultCode,data);
        if (requestCode==PICK_IMAGE && fileCallback!=null) {
            Uri uri=resultCode==RESULT_OK && data!=null?data.getData():null;
            String mime=uri==null?null:getContentResolver().getType(uri);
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
        if(web!=null) web.destroy();super.onDestroy();
    }
}
