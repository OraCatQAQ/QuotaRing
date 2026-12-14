package com.orzcat.quotaring;

import android.app.*;
import android.content.*;
import android.text.SpannableString;
import android.text.Spanned;
import android.text.style.RelativeSizeSpan;
import android.view.View;
import android.widget.RemoteViews;
import java.text.SimpleDateFormat;
import java.util.*;
import org.json.*;

final class Notice {
  static final int[] COLORS = {0xff5cebb8, 0xff6ebfff, 0xffffbc66, 0xffc6a6ff};
  static final String[] NAMES = {"Codex", "Antigravity", "Grok", "ZCode"};
  static final int ID = 4771;
  static final String CHANNEL = "quotas";

  static void channel(Context c) {
    NotificationChannel ch =
        new NotificationChannel(CHANNEL, "订阅额度", NotificationManager.IMPORTANCE_LOW);
    ch.setDescription("在通知栏显示电脑同步的订阅余量");
    ch.setShowBadge(false);
    ch.setSound(null, null);
    c.getSystemService(NotificationManager.class).createNotificationChannel(ch);
  }

  static boolean enabled(Context c) {
    NotificationManager nm = c.getSystemService(NotificationManager.class);
    NotificationChannel ch = nm.getNotificationChannel(CHANNEL);
    return nm.areNotificationsEnabled()
        && (ch == null || ch.getImportance() != NotificationManager.IMPORTANCE_NONE);
  }

  static JSONObject provider(JSONObject data, int i) {
    JSONArray a = data.optJSONArray("providers");
    JSONObject p = a == null ? null : a.optJSONObject(i);
    return p != null ? p : new JSONObject();
  }

  static JSONObject primary(JSONObject p) {
    JSONArray a = p.optJSONArray("windows");
    if (a != null)
      for (int i = 0; i < a.length(); i++) {
        JSONObject w = a.optJSONObject(i);
        if (w != null
            && w.has("left")
            && (w.optLong("reset") == 0 || w.optLong("reset") * 1000L > System.currentTimeMillis()))
          return w;
      }
    return new JSONObject();
  }

  static String left(JSONObject p) {
    int n = RingArt.remaining(p);
    return n < 0 ? "—" : n + "%";
  }

  static String when(long time) {
    return time <= 0
        ? "等待更新"
        : new SimpleDateFormat("M/d HH:mm", Locale.CHINA).format(new Date(time * 1000L));
  }

  static boolean stale(Context c, JSONObject data) {
    return Link.prefs(c).contains("error")
        || System.currentTimeMillis() / 1000L - data.optLong("updated") > 1200;
  }

  private static RemoteViews compact(Context c, JSONObject data, boolean offline) {
    String app = c.getPackageName();
    RemoteViews row = new RemoteViews(app, R.layout.rings_compact);
    row.setViewVisibility(R.id.last_reading, offline ? View.VISIBLE : View.GONE);
    row.removeAllViews(R.id.ring_row);
    for (int i = 0; i < NAMES.length; i++) {
      RemoteViews cell = new RemoteViews(app, R.layout.ring_compact_cell);
      JSONObject provider = provider(data, i);
      int n = RingArt.remaining(provider);
      cell.setImageViewBitmap(R.id.ring_meter, RingArt.compact(i, n));
      cell.setTextViewText(R.id.ring_name, NAMES[i]);
      SpannableString value = new SpannableString(n < 0 ? "" : n + "%");
      if (n >= 0)
        value.setSpan(
            new RelativeSizeSpan(.78f),
            value.length() - 1,
            value.length(),
            Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
      cell.setTextViewText(R.id.ring_percent, value);
      cell.setContentDescription(R.id.ring_cell, NAMES[i] + (n < 0 ? " 暂无额度数据" : " 剩余 " + n + "%"));
      row.addView(R.id.ring_row, cell);
    }
    return row;
  }

  static String description(JSONObject data) {
    StringBuilder s = new StringBuilder();
    for (int i = 0; i < 4; i++) {
      if (i > 0) s.append("   ");
      s.append(NAMES[i]).append(" ").append(left(provider(data, i)));
    }
    return s.toString();
  }

  static void show(Context c) {
    if (!Link.paired(c) || !enabled(c)) return;
    try {
      c.getSystemService(NotificationManager.class).notify(ID, rings(c));
    } catch (SecurityException ignored) {
    }
  }

  static Notification rings(Context c) {
    JSONObject data = Link.current(c);
    boolean offline = stale(c, data);
    String text = description(data);
    int flags = PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE;
    PendingIntent open =
        PendingIntent.getActivity(
            c,
            0,
            new Intent(c, MainActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP),
            flags);
    PendingIntent refresh =
        PendingIntent.getBroadcast(c, 0, new Intent(c, RefreshReceiver.class), flags);
    RemoteViews layout = new RemoteViews(c.getPackageName(), R.layout.rings);
    layout.setImageViewBitmap(R.id.chart, RingArt.chart(data, true));
    layout.setContentDescription(R.id.chart, text);
    layout.setTextViewText(
        R.id.time, (offline ? "暂未同步 · 上次更新 " : "剩余额度 · 更新于 ") + when(data.optLong("updated")));
    // Retain a text alternative for readers and systems that suppress custom notification views.
    return new Notification.Builder(c, CHANNEL)
        .setSmallIcon(R.drawable.status)
        .setColor(COLORS[0])
        .setSubText(offline ? "离线" : null)
        .setContentTitle("Codex " + left(provider(data, 0)) + "    Grok " + left(provider(data, 2)))
        .setContentText(
            "Antigravity " + left(provider(data, 1)) + "    ZCode " + left(provider(data, 3)))
        .setWhen(data.optLong("updated") * 1000L)
        .setShowWhen(data.optLong("updated") > 0)
        .setCustomContentView(compact(c, data, offline))
        .setCustomBigContentView(layout)
        .setStyle(new Notification.DecoratedCustomViewStyle())
        .setOnlyAlertOnce(true)
        .setOngoing(true)
        .setLocalOnly(true)
        .setVisibility(Notification.VISIBILITY_PRIVATE)
        .setCategory(Notification.CATEGORY_STATUS)
        .setContentIntent(open)
        .addAction(new Notification.Action.Builder(null, "立即同步", refresh).build())
        .build();
  }
}
