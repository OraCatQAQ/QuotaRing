package com.orzcat.quotaring;

import android.app.*;
import android.content.*;
import android.net.Uri;
import android.widget.Toast;
import java.io.*;
import java.net.URL;
import java.util.concurrent.*;
import javax.net.ssl.HttpsURLConnection;
import org.json.JSONObject;

final class Updates {
  static final String release = "https://github.com/OraCatQAQ/QuotaRing/releases/latest";
  private static final String api =
      "https://api.github.com/repos/OraCatQAQ/QuotaRing/releases/latest";
  private static final ExecutorService io = Executors.newSingleThreadExecutor();
  private static final String channel = "versions";

  private static SharedPreferences store(Context c) {
    return c.getSharedPreferences("releases", 0);
  }

  static boolean auto(Context c) {
    return store(c).getBoolean("auto", true);
  }

  static String tag(Context c) {
    return store(c).getString("tag", "");
  }

  static boolean available(Context c) {
    return newer(tag(c), BuildConfig.VERSION_NAME);
  }

  static boolean newer(String t, String current) {
    if (!t.matches("v?[0-9]{1,6}([.][0-9]{1,6}){2}")) return false;
    String[] a = t.replace("v", "").split("[.]"), b = current.split("[.]");
    for (int i = 0; i < 3; i++) {
      int x = Integer.parseInt(a[i]), y = Integer.parseInt(b[i]);
      if (x != y) return x > y;
    }
    return false;
  }

  static Intent link() {
    return new Intent(Intent.ACTION_VIEW, Uri.parse(release));
  }

  static void settings(MainActivity a) {
    boolean[] options = {auto(a)};
    AlertDialog.Builder b =
        new AlertDialog.Builder(a)
            .setTitle("余量环  " + BuildConfig.VERSION_NAME)
            .setMultiChoiceItems(
                new String[] {"每天检查 GitHub 新版本"},
                options,
                (dialog, which, enabled) -> {
                  store(a).edit().putBoolean("auto", enabled).apply();
                  if (enabled) check(a, true);
                  else a.getSystemService(NotificationManager.class).cancel(4774);
                })
            .setPositiveButton("检查更新", (d, w) -> check(a, true))
            .setNegativeButton("关闭", null)
            .setNeutralButton(
                available(a) ? "新版 " + tag(a) : "版本记录",
                (d, w) -> {
                  try {
                    a.startActivity(link());
                  } catch (ActivityNotFoundException ignored) {
                    Toast.makeText(a, release, Toast.LENGTH_LONG).show();
                  }
                });
    b.show();
  }

  static void check(MainActivity activity, boolean manual) {
    Context c = activity.getApplicationContext();
    io.execute(
        () -> {
          String result = fetch(c, manual);
          if (result == null) return;
          activity.runOnUiThread(
              () -> {
                if (activity.isFinishing() || activity.isDestroyed()) return;
                if (manual) Toast.makeText(activity, result, Toast.LENGTH_LONG).show();
                activity.updateBadge();
              });
        });
  }

  static synchronized String fetch(Context c, boolean manual) {
    long now = System.currentTimeMillis();
    SharedPreferences s = store(c);
    if (!manual && (!auto(c) || s.getLong("next", 0) > now)) return null;
    HttpsURLConnection conn = null;
    try {
      conn = (HttpsURLConnection) new URL(api).openConnection();
      conn.setInstanceFollowRedirects(false);
      conn.setConnectTimeout(5000);
      conn.setReadTimeout(6000);
      conn.setUseCaches(false);
      conn.setRequestProperty("User-Agent", "QuotaRing/" + BuildConfig.VERSION_NAME);
      if (conn.getResponseCode() != 200) throw new IOException();
      JSONObject data;
      try (InputStream input = conn.getInputStream();
          ByteArrayOutputStream output = new ByteArrayOutputStream()) {
        byte[] buf = new byte[8192];
        for (int n; (n = input.read(buf)) >= 0; ) {
          if (n + output.size() > 1048576) throw new IOException();
          output.write(buf, 0, n);
        }
        data = new JSONObject(output.toString("UTF-8"));
      }
      String latest = data.getString("tag_name");
      if (data.getBoolean("draft")
          || data.getBoolean("prerelease")
          || !latest.matches("v?[0-9]{1,6}([.][0-9]{1,6}){2}")) throw new IOException();
      boolean notify = !latest.equals(tag(c));
      s.edit().putString("tag", latest).putLong("next", now + 86400000L).apply();
      if (!available(c)) return "已是最新版本";
      if ((manual || notify) && (manual || auto(c))) notifyVersion(c, latest);
      return "发现新版本 " + latest + "，点左上角版本号查看";
    } catch (Exception e) {
      s.edit().putLong("next", now + 3600000L).apply();
      return "暂时无法连接 GitHub，请稍后再试";
    } finally {
      if (conn != null) conn.disconnect();
    }
  }

  static void notifyVersion(Context c, String tag) {
    NotificationManager n = c.getSystemService(NotificationManager.class);
    if (!n.areNotificationsEnabled()) return;
    n.createNotificationChannel(
        new NotificationChannel(channel, "版本更新", NotificationManager.IMPORTANCE_LOW));
    PendingIntent p =
        PendingIntent.getActivity(
            c, 5, link(), PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
    n.notify(
        4774,
        new Notification.Builder(c, channel)
            .setSmallIcon(R.drawable.status)
            .setContentTitle("余量环 " + tag + " 已发布")
            .setContentText("在 GitHub 查看版本说明和安装包")
            .setContentIntent(p)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .build());
  }
}
