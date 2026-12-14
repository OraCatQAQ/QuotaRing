package com.orzcat.quotaring;

import android.graphics.*;
import org.json.JSONObject;

/** One meter shape for the system notification and the dashboard. */
final class RingArt {
  // Slightly deeper hues keep the transparent compact meters visible on white surfaces.
  private static final int[] COMPACT = {0xff10c894, 0xff42a6ff, 0xffffad3e, 0xffac7aff};
  private static final int[] SHADOW = {0xff039773, 0xff2776e5, 0xffe67a13, 0xff8454df};

  private RingArt() {}

  static int remaining(JSONObject provider) {
    return Math.min(100, Notice.primary(provider).optInt("left", -1));
  }

  static Bitmap compact(int index, int left) {
    // Only the stroke is rasterized. Android applies its own light/dark text colors.
    Bitmap bitmap = Bitmap.createBitmap(144, 144, Bitmap.Config.ARGB_8888);
    paintMeter(new Canvas(bitmap), index, left, 72, 72, 71, true);
    return bitmap;
  }

  private static void paintMeter(
      Canvas canvas, int index, int left, float cx, float cy, float outer, boolean compact) {
    int bright = compact ? COMPACT[index] : Notice.COLORS[index];
    int deep = compact ? SHADOW[index] : COMPACT[index];
    float stroke = outer * (compact ? 0.192f : 0.18f);
    float radius = outer - stroke / 2;
    Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
    p.setStyle(Paint.Style.STROKE);
    p.setStrokeCap(Paint.Cap.ROUND);
    p.setStrokeWidth(stroke);
    p.setColor(bright);
    p.setAlpha(compact ? 57 : 49);
    canvas.drawCircle(cx, cy, radius, p);
    if (left > 0) {
      p.setAlpha(255);
      p.setShader(
          new LinearGradient(
              cx - outer, cy - outer, cx + outer, cy + outer, bright, deep, Shader.TileMode.CLAMP));
      // Preserve a visible gap for partially filled rings even very close to 100%.
      if (left == 100) canvas.drawCircle(cx, cy, radius, p);
      else {
        float cap = (float) Math.toDegrees(Math.asin(stroke / (2 * radius)));
        float sweep = 360 * left / 100f;
        canvas.drawArc(
            cx - radius,
            cy - radius,
            cx + radius,
            cy + radius,
            -90 + Math.min(cap, sweep / 2),
            Math.max(.1f, sweep - 2 * cap),
            false,
            p);
      }
    } else if (left < 0) {
      missingSymbol(canvas, index, cx, cy, outer, compact ? deep : bright);
    }
  }

  // Match the Mac widget's placeholders. An actual 0% always has a numeric label.
  private static void missingSymbol(
      Canvas canvas, int index, float x, float y, float radius, int color) {
    Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
    p.setColor(color);
    canvas.save();
    canvas.translate(x, y);
    canvas.scale(radius / 24f, radius / 24f);
    Path path = new Path();
    switch (index) {
      case 0:
        p.setStrokeWidth(2.6f);
        p.setStrokeCap(Paint.Cap.ROUND);
        p.setStrokeJoin(Paint.Join.ROUND);
        p.setStyle(Paint.Style.STROKE);
        path.moveTo(-6, -5);
        path.lineTo(-11, 0);
        path.lineTo(-6, 5);
        path.moveTo(6, -5);
        path.lineTo(11, 0);
        path.lineTo(6, 5);
        path.moveTo(2.2f, -8);
        path.lineTo(-2.2f, 8);
        break;
      case 1:
        path.moveTo(-12, 7);
        path.lineTo(-5, -5);
        path.lineTo(-2, 0);
        path.lineTo(3, -9);
        path.lineTo(12, 7);
        path.close();
        break;
      case 2:
        path.moveTo(0, -11);
        path.cubicTo(2, -3, 3, -2, 11, 0);
        path.cubicTo(3, 2, 2, 3, 0, 11);
        path.cubicTo(-2, 3, -3, 2, -11, 0);
        path.cubicTo(-3, -2, -2, -3, 0, -11);
        break;
      default:
        path.moveTo(4, -11);
        path.lineTo(-8, 2);
        path.lineTo(-1, 2);
        path.lineTo(-4, 11);
        path.lineTo(8, -2);
        path.lineTo(1, -2);
        path.close();
        break;
    }
    canvas.drawPath(path, p);
    canvas.restore();
  }

  static Bitmap chart(JSONObject data, boolean inNotice) {
    final int width = 800, height = inNotice ? 240 : 260;
    Bitmap bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
    Canvas canvas = new Canvas(bitmap);
    Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
    if (inNotice) {
      p.setShader(
          new LinearGradient(0, 0, width, height, 0xff172a34, 0xff101422, Shader.TileMode.CLAMP));
      canvas.drawRoundRect(0, 0, width, height, 36, 36, p);
      p.setShader(null);
    }
    p.setTextAlign(Paint.Align.CENTER);
    for (int i = 0; i < 4; i++) {
      float cx = i * 200 + 100, cy = inNotice ? 93 : 96;
      int left = remaining(Notice.provider(data, i));
      paintMeter(canvas, i, left, cx, cy, inNotice ? 69 : 78, false);
      if (left >= 0) {
        p.setColor(Color.WHITE);
        p.setTypeface(Typeface.create("sans-serif", Typeface.BOLD));
        p.setTextSize(left == 100 ? 39 : 44);
        canvas.drawText(left + "%", cx, cy - (p.ascent() + p.descent()) / 2, p);
      }
      p.setColor(0xffedf3fb);
      p.setTextSize(30);
      p.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
      canvas.drawText(Notice.NAMES[i], cx, inNotice ? 207 : 225, p);
    }
    return bitmap;
  }
}
