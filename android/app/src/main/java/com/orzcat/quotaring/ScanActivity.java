package com.orzcat.quotaring;

import android.app.Activity;
import android.content.Intent;
import android.graphics.*;
import android.hardware.Camera;
import android.os.Bundle;
import android.view.*;
import android.widget.*;
import com.google.zxing.*;
import com.google.zxing.common.HybridBinarizer;
import com.google.zxing.qrcode.QRCodeReader;
import java.io.InputStream;
import java.util.*;

@SuppressWarnings("deprecation")
public final class ScanActivity extends Activity implements SurfaceHolder.Callback {
  private Camera camera;
  private boolean waiting, finished;
  private SurfaceView surface;
  private TextView prompt;

  private int dp(int v) {
    return Math.round(getResources().getDisplayMetrics().density * v);
  }

  @Override
  protected void onCreate(Bundle state) {
    super.onCreate(state);
    FrameLayout root = new FrameLayout(this);
    root.setBackgroundColor(0xff0d141c);
    surface = new SurfaceView(this);
    root.addView(surface);
    surface.getHolder().addCallback(this);
    View mask =
        new View(this) {
          @Override
          protected void onDraw(Canvas c) {
            int w = getWidth(), h = getHeight(), r = Math.min(w, h) / 3;
            Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
            int l = w / 2 - r, t = h / 2 - r;
            p.setColor(0x99101a24);
            c.drawRect(0, 0, w, t, p);
            c.drawRect(0, h - t, w, h, p);
            c.drawRect(0, t, l, h - t, p);
            c.drawRect(w - l, t, w, h - t, p);
            p.setColor(Notice.COLORS[0]);
            p.setStyle(Paint.Style.STROKE);
            p.setStrokeWidth(dp(3));
            c.drawRoundRect(new RectF(l, t, w - l, h - t), dp(16), dp(16), p);
          }
        };
    root.addView(mask);
    prompt = new TextView(this);
    prompt.setText("将电脑上的配对码放入框内");
    prompt.setTextColor(Color.WHITE);
    prompt.setTextSize(17);
    prompt.setGravity(Gravity.CENTER);
    FrameLayout.LayoutParams bar = new FrameLayout.LayoutParams(-1, dp(90), Gravity.TOP);
    bar.topMargin = dp(55);
    root.addView(prompt, bar);
    TextView back = new TextView(this);
    back.setText("取消");
    back.setTextSize(18);
    back.setTextColor(Color.WHITE);
    back.setGravity(Gravity.CENTER);
    back.setOnClickListener(v -> finish());
    FrameLayout.LayoutParams f = new FrameLayout.LayoutParams(-1, dp(70), Gravity.BOTTOM);
    f.bottomMargin = dp(48);
    root.addView(back, f);
    setContentView(root);
  }

  @Override
  protected void onResume() {
    super.onResume();
    if (surface.getHolder().getSurface().isValid()) start();
  }

  @Override
  protected void onPause() {
    stop();
    super.onPause();
  }

  @Override
  public void surfaceCreated(SurfaceHolder holder) {
    start();
  }

  @Override
  public void surfaceChanged(SurfaceHolder holder, int fmt, int w, int h) {}

  @Override
  public void surfaceDestroyed(SurfaceHolder holder) {
    stop();
  }

  private void start() {
    if (camera != null || finished) return;
    try {
      camera = Camera.open();
      Camera.Parameters params = camera.getParameters();
      Camera.Size best = null;
      for (Camera.Size size : params.getSupportedPreviewSizes()) {
        if (size.width <= 1440 && (best == null || size.width > best.width)) best = size;
      }
      if (best != null) params.setPreviewSize(best.width, best.height);
      if (params.getSupportedFocusModes().contains(Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE))
        params.setFocusMode(Camera.Parameters.FOCUS_MODE_CONTINUOUS_PICTURE);
      params.setPreviewFormat(ImageFormat.NV21);
      camera.setParameters(params);
      camera.setDisplayOrientation(90);
      camera.setPreviewDisplay(surface.getHolder());
      Camera.Size dim = camera.getParameters().getPreviewSize();
      camera.setPreviewCallback(
          (pixels, cam) -> {
            if (waiting || finished || pixels == null) return;
            waiting = true;
            byte[] luma = Arrays.copyOf(pixels, dim.width * dim.height);
            Link.io.execute(
                () -> {
                  String raw =
                      decode(
                          new PlanarYUVLuminanceSource(
                              luma, dim.width, dim.height, 0, 0, dim.width, dim.height, false));
                  runOnUiThread(
                      () -> {
                        waiting = false;
                        if (raw == null || finished) return;
                        if (!raw.startsWith("qring://pair?")) {
                          prompt.setText("请扫描余量环电脑端的配对码");
                          return;
                        }
                        finished = true;
                        setResult(RESULT_OK, new Intent().putExtra("qr", raw));
                        finish();
                      });
                });
          });
      camera.startPreview();
    } catch (Exception e) {
      stop();
      prompt.setText("相机不可用，请返回并从相册识别配对码");
    }
  }

  private void stop() {
    if (camera != null) {
      camera.setPreviewCallback(null);
      camera.stopPreview();
      camera.release();
      camera = null;
    }
  }

  private static String decode(LuminanceSource src) {
    // Windows terminals may render dark modules on light cells or the reverse.
    for (LuminanceSource candidate : new LuminanceSource[] {src, src.invert()}) {
      try {
        return new QRCodeReader()
            .decode(
                new BinaryBitmap(new HybridBinarizer(candidate)),
                Collections.singletonMap(DecodeHintType.TRY_HARDER, Boolean.TRUE))
            .getText();
      } catch (ReaderException ignored) {
      }
    }
    return null;
  }

  static String readImage(Activity a, android.net.Uri uri) throws Exception {
    BitmapFactory.Options options = new BitmapFactory.Options();
    options.inJustDecodeBounds = true;
    try (InputStream in = a.getContentResolver().openInputStream(uri)) {
      BitmapFactory.decodeStream(in, null, options);
    }
    if (options.outWidth <= 0 || options.outHeight <= 0) throw new IllegalArgumentException();
    options.inJustDecodeBounds = false;
    options.inSampleSize = 1;
    while (Math.max(options.outWidth, options.outHeight) / options.inSampleSize > 2200)
      options.inSampleSize *= 2;
    Bitmap image;
    try (InputStream in = a.getContentResolver().openInputStream(uri)) {
      image = BitmapFactory.decodeStream(in, null, options);
    }
    int w = image.getWidth(), h = image.getHeight();
    int[] pixels = new int[w * h];
    image.getPixels(pixels, 0, w, 0, 0, w, h);
    image.recycle();
    return decode(new RGBLuminanceSource(w, h, pixels));
  }
}
