package app.patrontv.helper;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.os.Message;
import android.util.Log;
import android.view.Gravity;
import android.view.ViewGroup.LayoutParams;
import android.webkit.CookieManager;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebStorage;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * Opens Patreon's own sign-in page, then passes the finished session to the TV.
 * The password is only ever typed into Patreon's page. Nothing is kept on the phone afterwards.
 */
public final class MainActivity extends Activity {
    private static final String LOGIN = "https://www.patreon.com/login";
    private static final String NEW_PASSWORD = "https://www.patreon.com/forgot-password";
    private static final int INK = Color.rgb(245, 245, 247), SOFT = Color.rgb(180, 180, 187);

    private TvLink tv;
    private WebView web, popup;
    private FrameLayout browser;
    private TextView status;
    private String lastTried = "";
    private boolean isSending;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        open(getIntent());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        open(intent);
    }

    private void open(Intent intent) {
        Uri link = intent.getData();
        tv = link == null ? null : TvLink.from(link.getQueryParameter("h"), link.getQueryParameter("k"));
        if (tv == null) {
            showMessage("Sign in to PatronTV", link == null
                    ? "Open PatronTV on your Apple TV and scan the code on its sign-in screen with your camera. Then choose “Use the phone app”."
                    : "That link doesn’t lead to a TV on your home network. Scan the code on your TV again.", null, null);
        } else {
            showMessage("Sign in your TV?", "Patreon’s own sign-in page opens next. When you’ve signed in, the TV at "
                    + tv.address.split(":")[0] + " will be signed in to your account.\n\nOnly continue if you’ve just scanned the code on your own TV.",
                    "Continue", this::showSignIn);
        }
    }

    private static boolean isGoogleSignIn(Uri url) {
        return "accounts.google.com".equals(url.getHost());
    }

    // Screens

    private void showSignIn() {
        clearBrowser();
        lastTried = "";
        LinearLayout page = column(0);
        status = text("Sign in below. Use your email address, even if you normally use Google.", 15, SOFT, false);
        status.setPadding(dp(20), dp(14), dp(20), dp(14));
        page.addView(status);

        browser = new FrameLayout(this);
        web = newWebView();
        browser.addView(web);
        page.addView(browser, new LinearLayout.LayoutParams(LayoutParams.MATCH_PARENT, 0, 1));
        setContentView(page);
        web.loadUrl(LOGIN);
    }

    private WebView newWebView() {
        WebView view = new WebView(this);
        view.getSettings().setJavaScriptEnabled(true);
        view.getSettings().setDomStorageEnabled(true);
        view.getSettings().setSupportMultipleWindows(true);
        CookieManager.getInstance().setAcceptCookie(true);
        CookieManager.getInstance().setAcceptThirdPartyCookies(view, true);
        view.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                if (request.isForMainFrame() && isGoogleSignIn(request.getUrl())) {
                    explainGoogle();
                    return true;
                }
                return !"https".equals(request.getUrl().getScheme());
            }

            @Override
            public void onPageStarted(WebView view, String url, android.graphics.Bitmap icon) {
                Uri page = Uri.parse(url);
                // Only the address without its details, to help track down a page that won't load.
                Log.i("PatronTV", "Opening " + page.getHost() + page.getPath());
                if (isGoogleSignIn(page)) explainGoogle();
            }

            @Override
            public void onReceivedHttpError(WebView view, WebResourceRequest request, android.webkit.WebResourceResponse reply) {
                if (request.isForMainFrame()) Log.i("PatronTV", "Page answered " + reply.getStatusCode());
            }

            @Override
            public void onReceivedError(WebView view, WebResourceRequest request, android.webkit.WebResourceError error) {
                if (request.isForMainFrame()) Log.i("PatronTV", "Page failed: " + error.getDescription());
            }

            @Override
            public void onPageFinished(WebView view, String url) {
                if (view == web) offerSession(url);
            }

            @Override
            public void doUpdateVisitedHistory(WebView view, String url, boolean isReload) {
                if (view == web) offerSession(url);
            }
        });
        // Apple and Facebook sign-in open a second window and report back to the first.
        view.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onCreateWindow(WebView opener, boolean isDialog, boolean isUserGesture, Message result) {
                if (browser == null || !isUserGesture) return false;
                closePopup();
                popup = newWebView();
                browser.addView(popup);
                ((WebView.WebViewTransport) result.obj).setWebView(popup);
                result.sendToTarget();
                return true;
            }

            @Override
            public void onCloseWindow(WebView window) {
                if (window == popup) closePopup();
            }
        });
        return view;
    }

    private void closePopup() {
        if (popup == null) return;
        WebView old = popup;
        popup = null;
        browser.removeView(old);
        // Not while it's still calling us.
        old.post(old::destroy);
    }

    /** Google refuses to sign anyone in from inside another app, so point to the way that works. */
    private void explainGoogle() {
        if (web == null) return;
        web.stopLoading();
        showMessage("Use your email instead", "Google doesn’t allow its sign-in button inside other apps, but your Gmail address works.\n\n"
                + "1. Tap “Create a password” and ask Patreon to email your Gmail address.\n"
                + "2. Come back here and sign in with that address and your new password.",
                "Create a password", () -> startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(NEW_PASSWORD))),
                "Sign in with email", this::showSignIn);
    }

    private void showMessage(String title, String message, String action, Runnable run) {
        showMessage(title, message, action, run, null, null);
    }

    private void showMessage(String title, String message, String action, Runnable run, String second, Runnable runSecond) {
        web = null;
        popup = null;
        browser = null;
        LinearLayout page = column(dp(24));
        page.setGravity(Gravity.CENTER_VERTICAL);
        page.addView(text(title, 30, INK, true));
        TextView body = text(message, 17, SOFT, false);
        body.setLineSpacing(0, 1.25f);
        body.setPadding(0, dp(16), 0, dp(28));
        page.addView(body);
        if (action != null) page.addView(button(action, true, run), new LinearLayout.LayoutParams(LayoutParams.MATCH_PARENT, dp(56)));
        if (second != null) {
            LinearLayout.LayoutParams below = new LinearLayout.LayoutParams(LayoutParams.MATCH_PARENT, dp(56));
            below.topMargin = dp(14);
            page.addView(button(second, false, runSecond), below);
        }
        setContentView(page);
    }

    // Handing over the session

    /** Once Patreon has moved on from its sign-in page, asks the TV whether the session works. */
    private void offerSession(String url) {
        Uri page = Uri.parse(url);
        String host = page.getHost() == null ? "" : page.getHost();
        String path = page.getPath() == null ? "" : page.getPath();
        if (isSending || !(host.equals("patreon.com") || host.endsWith(".patreon.com"))) return;
        if (path.startsWith("/login") || path.startsWith("/signup") || path.startsWith("/auth")) return;

        String session = cookie("session_id");
        if (session == null || (session + path).equals(lastTried)) return;
        lastTried = session + path;

        JSONObject message = new JSONObject();
        try {
            message.put("kind", "session").put("session_id", session).put("device_id", cookie("patreon_device_id"));
        } catch (JSONException e) {
            return;
        }
        isSending = true;
        status.setText("Signing in your TV…");
        TvLink link = tv;
        new Thread(() -> {
            String state;
            try {
                String reply = link.send(message.toString());
                state = reply.equals("expired") ? reply : new JSONObject(reply).optString("state");
            } catch (Exception e) {
                state = "unreachable";
            }
            String result = state;
            runOnUiThread(() -> sent(result));
        }).start();
    }

    private void sent(String state) {
        isSending = false;
        if (web == null) return;
        switch (state) {
            case "done":
                clearBrowser();
                showMessage("You’re signed in", "Your videos are on the TV now. You won’t need this app again unless you sign out.", "Close", this::finish);
                break;
            case "expired":
                clearBrowser();
                showMessage("Scan the code again", "The code on your TV has changed. Scan the one it’s showing now.", null, null);
                break;
            case "unreachable":
                lastTried = "";
                showMessage("Can’t reach your TV", "Check that this phone is on the same Wi-Fi and the TV is still showing the sign-in screen.",
                        "Try again", this::showSignIn);
                break;
            default:
                // Not signed in yet, so leave Patreon's page to carry on.
                status.setText("Finish signing in below.");
        }
    }

    private String cookie(String name) {
        String all = CookieManager.getInstance().getCookie("https://www.patreon.com");
        if (all == null) return null;
        for (String part : all.split(";")) {
            String[] pair = part.trim().split("=", 2);
            if (pair.length == 2 && pair[0].equals(name) && !pair[1].isEmpty()) return pair[1];
        }
        return null;
    }

    private static void clearBrowser() {
        CookieManager.getInstance().removeAllCookies(null);
        CookieManager.getInstance().flush();
        WebStorage.getInstance().deleteAllData();
    }

    @Override
    public void onBackPressed() {
        if (popup != null) closePopup();
        else if (web != null && web.canGoBack()) web.goBack();
        else super.onBackPressed();
    }

    // Building blocks

    private LinearLayout column(int padding) {
        LinearLayout layout = new LinearLayout(this);
        layout.setOrientation(LinearLayout.VERTICAL);
        layout.setPadding(padding, padding, padding, padding);
        layout.setBackgroundColor(Color.rgb(16, 16, 19));
        return layout;
    }

    private Button button(String title, boolean isMain, Runnable run) {
        Button button = new Button(this);
        button.setText(title);
        button.setAllCaps(false);
        button.setTextSize(18);
        button.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        button.setTextColor(isMain ? Color.rgb(16, 16, 19) : INK);
        button.setStateListAnimator(null);
        GradientDrawable shape = new GradientDrawable();
        shape.setColor(isMain ? INK : Color.rgb(42, 42, 49));
        shape.setCornerRadius(dp(28));
        button.setBackground(shape);
        button.setOnClickListener(v -> run.run());
        return button;
    }

    private TextView text(String value, int size, int color, boolean isTitle) {
        TextView view = new TextView(this);
        view.setText(value);
        view.setTextSize(size);
        view.setTextColor(color);
        if (isTitle) view.setTypeface(Typeface.create("sans-serif", Typeface.BOLD));
        return view;
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }
}
