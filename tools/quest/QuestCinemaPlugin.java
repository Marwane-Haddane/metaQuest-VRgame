package com.ensaf.auditorium;

import android.app.Activity;
import android.app.Presentation;
import android.content.Context;
import android.graphics.PixelFormat;
import android.hardware.display.DisplayManager;
import android.hardware.display.VirtualDisplay;
import android.media.Image;
import android.media.ImageReader;
import android.os.SystemClock;
import android.view.MotionEvent;
import android.view.WindowManager;
import android.webkit.ConsoleMessage;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;

import java.nio.ByteBuffer;

public final class QuestCinemaPlugin extends GodotPlugin {
    private static final int WIDTH = 960;
    private static final int HEIGHT = 540;
    private static final byte[] NO_FRAME = new byte[0];
    private static final String PLAYER_HTML = """
        <!doctype html><html><head>
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>html,body,#cinema{background:#000;margin:0;width:100%%;height:100%%;overflow:hidden;border:0}</style>
        </head><body><div id="cinema"></div>
        <script>
        function onYouTubeIframeAPIReady() {
          const player = new YT.Player('cinema', {
            width:'100%%',height:'100%%',videoId:'%1$s',
            playerVars:{autoplay:1,playsinline:1,origin:'%2$s'},
            events:{
              onReady:()=>console.info('ENSA_YOUTUBE_READY'),
              onError:(event)=>console.info('ENSA_YOUTUBE_ERROR:' + event.data)
            }
          });
        }
        </script><script src="https://www.youtube.com/iframe_api"
           onerror="console.info('ENSA_YOUTUBE_ERROR:network')"></script></body></html>
        """;

    private final Object captureLock = new Object();
    private ImageReader reader;
    private VirtualDisplay display;
    private Presentation presentation;
    private WebView player;
    private volatile String state = "";
    private long downTime;

    public QuestCinemaPlugin(Godot godot) {
        super(godot);
    }

    @Override
    public String getPluginName() {
        return "QuestCinema";
    }

    @UsedByGodot
    public boolean playVideo(String videoId) {
        if (!videoId.matches("[A-Za-z0-9_-]{11}") || getActivity() == null) {
            return false;
        }
        state = "loading";
        runOnUiThread(() -> open(videoId));
        return true;
    }

    private void open(String videoId) {
        closePlayer();
        state = "loading";
        Activity activity = getActivity();
        if (activity == null || activity.isFinishing()) {
            state = "error:player";
            return;
        }
        try {
            synchronized (captureLock) {
                reader = ImageReader.newInstance(WIDTH, HEIGHT, PixelFormat.RGBA_8888, 3);
            }
            DisplayManager manager = (DisplayManager) activity.getSystemService(Context.DISPLAY_SERVICE);
            display = manager.createVirtualDisplay("ENSA cinema", WIDTH, HEIGHT, 160, reader.getSurface(),
                DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION | DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY);
            if (display == null) {
                throw new IllegalStateException("Cannot create cinema display");
            }
            presentation = new Presentation(activity, display.getDisplay());
            presentation.getWindow().addFlags(WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED);
            player = new WebView(presentation.getContext());
            player.setBackgroundColor(android.graphics.Color.BLACK);
            player.getSettings().setJavaScriptEnabled(true);
            player.getSettings().setDomStorageEnabled(true);
            player.getSettings().setAllowFileAccess(false);
            player.getSettings().setAllowContentAccess(false);
            player.getSettings().setMediaPlaybackRequiresUserGesture(false);
            player.setWebViewClient(new WebViewClient() {
                @Override
                public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                    return request.isForMainFrame() || !"https".equals(request.getUrl().getScheme());
                }

                @Override
                public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) {
                    closePlayer();
                    state = "error:player";
                    return true;
                }
            });
            player.setWebChromeClient(new WebChromeClient() {
                @Override
                public boolean onConsoleMessage(ConsoleMessage message) {
                    String text = message.message();
                    if (text.equals("ENSA_YOUTUBE_READY")) {
                        if (state.equals("loading")) state = "ready";
                    } else if (text.startsWith("ENSA_YOUTUBE_ERROR:")) {
                        state = "error:" + text.substring("ENSA_YOUTUBE_ERROR:".length());
                    }
                    return true;
                }
            });
            presentation.setContentView(player);
            presentation.show();
            String origin = "https://" + activity.getPackageName();
            player.loadDataWithBaseURL(origin + "/", String.format(PLAYER_HTML, videoId, origin), "text/html", "UTF-8", null);
        } catch (RuntimeException error) {
            android.util.Log.e("QuestCinema", "Could not launch YouTube", error);
            closePlayer();
            state = "error:player";
        }
    }

    @UsedByGodot
    public String playbackState() {
        return state;
    }

    @UsedByGodot
    public byte[] takeFrame() {
        synchronized (captureLock) {
            if (reader == null) return NO_FRAME;
            try (Image image = reader.acquireLatestImage()) {
                if (image == null) return NO_FRAME;
                Image.Plane plane = image.getPlanes()[0];
                ByteBuffer buffer = plane.getBuffer();
                byte[] pixels = new byte[WIDTH * HEIGHT * 4];
                int rowBytes = WIDTH * 4;
                for (int y = 0; y < HEIGHT; y++) {
                    buffer.position(y * plane.getRowStride());
                    buffer.get(pixels, y * rowBytes, rowBytes);
                }
                return pixels;
            }
        }
    }

    @UsedByGodot
    public void touchPlayer(int action, float x, float y) {
        runOnUiThread(() -> {
            if (player == null) return;
            long now = SystemClock.uptimeMillis();
            if (action == MotionEvent.ACTION_DOWN) downTime = now;
            if (downTime == 0) return;
            MotionEvent event = MotionEvent.obtain(downTime, now, action, x * player.getWidth(), y * player.getHeight(), 0);
            player.dispatchTouchEvent(event);
            event.recycle();
            if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) downTime = 0;
        });
    }

    @UsedByGodot
    public void stopVideo() {
        runOnUiThread(() -> {
            closePlayer();
            state = "";
        });
    }

    @Override
    public void onMainDestroy() {
        stopVideo();
    }

    private void closePlayer() {
        downTime = 0;
        if (player != null) {
            player.stopLoading();
            if (presentation != null) presentation.dismiss();
            player.destroy();
            player = null;
        } else if (presentation != null) {
            presentation.dismiss();
        }
        presentation = null;
        if (display != null) {
            display.release();
            display = null;
        }
        synchronized (captureLock) {
            if (reader != null) {
                reader.close();
                reader = null;
            }
        }
    }
}
