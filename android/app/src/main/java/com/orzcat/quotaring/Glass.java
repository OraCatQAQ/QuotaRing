package com.orzcat.quotaring;

import android.graphics.*;
import android.graphics.drawable.*;

// The aurora is pre-diffused. No framebuffer copies or continuous blur passes.
final class Glass extends Drawable {
  private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
  private final Shader[] lights = new Shader[3];

  @Override
  protected void onBoundsChange(Rect r) {
    float d = Math.max(r.width(), r.height());
    if (d == 0) return;
    lights[0] =
        new RadialGradient(
            r.width() * .04f, 0, d * .62f, 0x7321b39d, 0x000f8376, Shader.TileMode.CLAMP);
    lights[1] =
        new RadialGradient(
            r.width(), r.height() * .34f, d * .52f, 0x5c416af2, 0x001c45b7, Shader.TileMode.CLAMP);
    lights[2] =
        new RadialGradient(
            r.width() * .3f,
            r.height() * 1.03f,
            d * .54f,
            0x383f2e93,
            0x004634aa,
            Shader.TileMode.CLAMP);
  }

  @Override
  public void draw(Canvas c) {
    c.drawColor(0xff090f1c);
    for (Shader s : lights)
      if (s != null) {
        paint.setShader(s);
        c.drawRect(getBounds(), paint);
      }
  }

  @Override
  public void setAlpha(int a) {
    paint.setAlpha(a);
  }

  @Override
  public void setColorFilter(ColorFilter f) {
    paint.setColorFilter(f);
  }

  @Override
  public int getOpacity() {
    return PixelFormat.OPAQUE;
  }

  static Drawable panel(int radius, int stroke) {
    GradientDrawable shell =
        new GradientDrawable(
            GradientDrawable.Orientation.TL_BR, new int[] {0x66efffff, 0x13cfeaf7, 0x38b6d6ff});
    shell.setCornerRadius(radius);
    GradientDrawable sheet =
        new GradientDrawable(
            GradientDrawable.Orientation.TL_BR, new int[] {0xc5233a48, 0xb5182336, 0xc71b2438});
    sheet.setCornerRadius(radius - stroke);
    LayerDrawable out = new LayerDrawable(new Drawable[] {shell, sheet});
    out.setLayerInset(1, stroke, stroke, stroke, stroke);
    return out;
  }
}
