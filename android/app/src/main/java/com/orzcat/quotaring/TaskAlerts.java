package com.orzcat.quotaring;

import android.app.*;
import android.content.*;
import android.media.AudioAttributes;
import android.provider.Settings;
import java.text.SimpleDateFormat;
import java.util.*;
import org.json.*;

final class TaskAlerts {
  static final String CHANNEL = "task_completion";
  private static final String[] KEYS = {"codex", "antigravity", "grok", "zcode", "test"};

  static void channel(Context c) {
    NotificationChannel ch =
        new NotificationChannel(CHANNEL, "任务完成", NotificationManager.IMPORTANCE_HIGH);
    ch.setDescription("电脑上的 AI 完成一轮任务时响铃");
    ch.setSound(
        Settings.System.DEFAULT_NOTIFICATION_URI,
        new AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build());
    ch.enableVibration(true);
    ch.setLockscreenVisibility(Notification.VISIBILITY_PRIVATE);
    c.getSystemService(NotificationManager.class).createNotificationChannel(ch);
  }

  static boolean allowed(Context c) {
    NotificationManager m = c.getSystemService(NotificationManager.class);
    NotificationChannel ch = m.getNotificationChannel(CHANNEL);
    return m.areNotificationsEnabled()
        && ch != null
        && ch.getImportance() != NotificationManager.IMPORTANCE_NONE;
  }

  static boolean audible(Context c) {
    NotificationChannel ch =
        c.getSystemService(NotificationManager.class).getNotificationChannel(CHANNEL);
    return allowed(c)
        && ch.getSound() != null
        && ch.getImportance() >= NotificationManager.IMPORTANCE_DEFAULT;
  }

  static String time(long at) {
    return new SimpleDateFormat("HH:mm", Locale.CHINA).format(new Date(at * 1000L));
  }

  private static String elapsed(long sec) {
    if (sec <= 0) return "";
    if (sec < 60) return "  ·  用时 " + sec + " 秒";
    if (sec < 3600) return "  ·  用时 " + sec / 60 + " 分 " + sec % 60 + " 秒";
    return "  ·  用时 " + sec / 3600 + " 小时 " + (sec % 3600) / 60 + " 分";
  }

  static void preview(Context c, long ms) {
    Notification n =
        new Notification.Builder(c, CHANNEL)
            .setSmallIcon(R.drawable.done)
            .setContentTitle("余量环 · 铃声测试")
            .setContentText("任务完成时将使用此提示音")
            .setCategory(Notification.CATEGORY_EVENT)
            .setWhen(ms)
            .setAutoCancel(true)
            .setTimeoutAfter(12000)
            .setLocalOnly(true)
            .build();
    c.getSystemService(NotificationManager.class).notify(4773, n);
  }

  // One notification per delivery, including a single chime after a Wi-Fi outage.
  static String post(Context c, JSONArray events, long cursor) throws JSONException {
    ArrayList<String> lines = new ArrayList<>();
    LinkedHashSet<String> sources = new LinkedHashSet<>();
    long lastTime = 0, lastId = 0, seconds = 0;
    int color = Notice.COLORS[0];
    for (int i = 0; i < events.length(); i++) {
      JSONObject e = events.getJSONObject(i);
      int k = Arrays.asList(KEYS).indexOf(e.getString("provider"));
      long id = e.getLong("id");
      if (k < 0 || id <= cursor) continue;
      String name = k == 4 ? "测试" : Notice.NAMES[k];
      sources.add(name);
      color = k == 4 ? Notice.COLORS[0] : Notice.COLORS[k];
      lastTime = e.getLong("at");
      lastId = id;
      seconds = e.optLong("seconds");
      lines.add(
          time(lastTime)
              + "  ·  "
              + (k == 4 ? "手机已收到电脑发来的测试提醒" : name + " 已完成本轮任务")
              + elapsed(e.optLong("seconds")));
    }
    if (lines.isEmpty()) return "";
    String title =
        lines.size() == 1
            ? (sources.contains("测试") ? "余量环 · 测试提醒" : sources.iterator().next() + " 任务完成")
            : lines.size() + " 条任务提醒";
    String body =
        lines.size() == 1
            ? (sources.contains("测试") ? lines.get(0) : time(lastTime) + " 完成" + elapsed(seconds))
            : String.join("、", sources) + "  ·  最近 " + time(lastTime);
    PendingIntent open =
        PendingIntent.getActivity(
            c,
            1,
            new Intent(c, MainActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
    Notification.Builder n =
        new Notification.Builder(c, CHANNEL)
            .setSmallIcon(R.drawable.done)
            .setColor(color)
            .setContentTitle(title)
            .setContentText(body)
            .setCategory(Notification.CATEGORY_EVENT)
            .setWhen(lastTime * 1000L)
            .setShowWhen(true)
            .setAutoCancel(true)
            .setContentIntent(open)
            .setLocalOnly(true)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE);
    if (lines.size() > 1) {
      Notification.InboxStyle style = new Notification.InboxStyle();
      for (int i = lines.size() - 1; i >= Math.max(0, lines.size() - 6); i--)
        style.addLine(lines.get(i));
      n.setStyle(style);
    }
    c.getSystemService(NotificationManager.class).notify("task-" + lastId, 4772, n.build());
    return time(lastTime) + "  ·  " + title;
  }
}
