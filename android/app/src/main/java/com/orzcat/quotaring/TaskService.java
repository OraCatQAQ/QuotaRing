package com.orzcat.quotaring;

import android.app.*;
import android.content.*;
import android.os.*;
import org.json.*;

// The ongoing four-ring notification also represents the live connection.
// A separate, audible notification is posted only for new completions.
public final class TaskService extends Service {
  static final String ENABLED = "alerts",
      STATE = "taskState",
      LAST = "lastAlert",
      CURSOR = "taskCursor";
  private static volatile TaskService active;
  private Thread worker;
  private volatile boolean stopped;

  static boolean wanted(Context c) {
    return Link.paired(c) && Link.prefs(c).getBoolean(ENABLED, false);
  }

  static void resume(Context c, boolean fromApp) {
    if (!Link.paired(c)) return;
    TaskAlerts.channel(c);
    if (fromApp && !Link.prefs(c).contains(ENABLED) && TaskAlerts.allowed(c))
      Link.prefs(c).edit().putBoolean(ENABLED, true).apply();
    if (!wanted(c) || !TaskAlerts.allowed(c)) {
      if (active != null) c.stopService(new Intent(c, TaskService.class));
      return;
    }
    if (active != null && !active.stopped) return;
    try {
      c.startForegroundService(new Intent(c, TaskService.class));
    } catch (IllegalStateException | SecurityException ex) {
      Link.prefs(c).edit().putString(STATE, "打开应用以恢复连接").apply();
    }
  }

  static void stop(Context c) {
    Link.prefs(c)
        .edit()
        .putBoolean(ENABLED, false)
        .remove(CURSOR)
        .remove(STATE)
        .remove(LAST)
        .apply();
    c.stopService(new Intent(c, TaskService.class));
  }

  public IBinder onBind(Intent i) {
    return null;
  }

  public int onStartCommand(Intent intent, int flags, int id) {
    Notice.channel(this);
    TaskAlerts.channel(this);
    if (!wanted(this) || !TaskAlerts.allowed(this)) {
      stopSelf();
      return START_NOT_STICKY;
    }
    if (worker == null) {
      try {
        startForeground(Notice.ID, Notice.rings(this));
      } catch (IllegalStateException | SecurityException ex) {
        Link.prefs(this).edit().putString(STATE, "系统限制后台连接，请重新打开余量环").apply();
        stopSelf();
        return START_NOT_STICKY;
      }
      active = this;
      worker = new Thread(this::listen, "QuotaRing-wait");
      worker.start();
    }
    return START_STICKY;
  }

  private boolean live() {
    return !stopped && active == this && wanted(this);
  }

  private void status(String text) {
    if (live()) Link.prefs(this).edit().putString(STATE, text).apply();
  }

  private void listen() {
    int retry = 2;
    boolean connected = false;
    status("正在连接电脑…");
    SharedPreferences prefs = Link.prefs(this);
    String link = prefs.getString("link", "");
    while (live() && TaskAlerts.allowed(this)) {
      try {
        long cursor = prefs.getLong(CURSOR, 0);
        JSONObject page = Link.taskPage(this, cursor, connected && cursor > 0);
        long next = page.getLong("cursor");
        JSONArray events = page.getJSONArray("events");
        if (next <= 0) throw new JSONException("cursor");
        if (!live() || !link.equals(prefs.getString("link", "")) || !TaskAlerts.allowed(this))
          break;
        String note = TaskAlerts.post(this, events, cursor);
        SharedPreferences.Editor edit = prefs.edit().putLong(CURSOR, next);
        if (!note.isEmpty()) edit.putString(LAST, note);
        edit.apply();
        connected = true;
        status("已连接，等待任务完成");
        retry = 2;
        continue;
      } catch (Link.Denied ex) {
        Link.io.execute(
            () -> {
              if (live() && link.equals(prefs.getString("link", ""))) Link.disconnect(this);
            });
        return;
      } catch (Link.NeedsUpdate ex) {
        status("请更新电脑端余量环至 1.1 或更高版本");
        retry = 30;
      } catch (Exception ex) {
        status("电脑离线，正在重连…");
      }
      connected = false;
      try {
        Thread.sleep(1000L * retry);
      } catch (InterruptedException ex) {
        return;
      }
      retry = Math.min(retry * 2, 30);
    }
    stopSelf();
  }

  public void onDestroy() {
    stopped = true;
    if (active == this) active = null;
    if (worker != null) worker.interrupt();
    stopForeground(Link.paired(this) ? STOP_FOREGROUND_DETACH : STOP_FOREGROUND_REMOVE);
    // Some Android versions remove a foreground notification before onDestroy.
    // Restore it as a normal, silent quota notification when alerts are off.
    Context app = getApplicationContext();
    new Handler(Looper.getMainLooper())
        .postDelayed(
            () -> {
              if (active == null && Link.paired(app)) Notice.show(app);
            },
            250);
    super.onDestroy();
  }
}
