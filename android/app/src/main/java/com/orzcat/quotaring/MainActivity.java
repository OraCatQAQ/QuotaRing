package com.orzcat.quotaring;

import android.Manifest;
import android.app.*;
import android.content.*;
import android.content.pm.PackageManager;
import android.graphics.*;
import android.graphics.drawable.GradientDrawable;
import android.os.*;
import android.provider.Settings;
import android.view.*;
import android.widget.*;
import org.json.*;

public final class MainActivity extends Activity {
  private final int mint = Notice.COLORS[0],
      white = 0xfff2f6fc,
      muted = 0xffacb9ca,
      ink = 0xff0f1922;
  private boolean busy;
  private int expanded = -1;
  private String message = "";
  private final SharedPreferences.OnSharedPreferenceChangeListener stateListener =
      (prefs, key) -> {
        if (key == null || TaskService.STATE.equals(key) || TaskService.LAST.equals(key)) render();
      };
  private ScrollView scroll;
  private LinearLayout body;

  private int dp(int v) {
    return Math.round(getResources().getDisplayMetrics().density * v);
  }

  private LinearLayout stack(boolean row) {
    LinearLayout g = new LinearLayout(this);
    g.setOrientation(row ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
    if (row) g.setGravity(Gravity.CENTER_VERTICAL);
    return g;
  }

  private void add(LinearLayout group, View v, int top) {
    LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
    p.topMargin = dp(top);
    group.addView(v, p);
  }

  private void flex(LinearLayout row, View v) {
    row.addView(v, new LinearLayout.LayoutParams(0, -2, 1));
  }

  private TextView label(String text, int size, int color, boolean bold) {
    TextView v = new TextView(this);
    v.setText(text);
    v.setTextSize(size);
    v.setTextColor(color);
    v.setTypeface(Typeface.create(bold ? "sans-serif-medium" : "sans-serif", Typeface.NORMAL));
    v.setIncludeFontPadding(false);
    v.setLineSpacing(dp(2), 1);
    return v;
  }

  private GradientDrawable rounded(int color, int radius) {
    GradientDrawable d = new GradientDrawable();
    d.setColor(color);
    d.setCornerRadius(dp(radius));
    return d;
  }

  private TextView action(String name, boolean solid, Runnable fn) {
    TextView btn = label(name, 15, solid ? ink : mint, true);
    btn.setGravity(Gravity.CENTER);
    btn.setMinHeight(dp(48));
    btn.setPadding(dp(12), dp(10), dp(12), dp(10));
    GradientDrawable shell =
        new GradientDrawable(
            GradientDrawable.Orientation.TL_BR,
            solid ? new int[] {0xff8ff6cd, 0xff52ddd2} : new int[] {0x2464edc3, 0x1046bbed});
    shell.setCornerRadius(dp(17));
    shell.setStroke(Math.max(1, dp(1) / 2), solid ? 0x6689fffd : 0x336ff8c5);
    btn.setBackground(
        new android.graphics.drawable.RippleDrawable(
            android.content.res.ColorStateList.valueOf(0x3cffffff), shell, null));
    btn.setOnClickListener(v -> fn.run());
    btn.setEnabled(!busy);
    if (busy) btn.setAlpha(0.6f);
    return btn;
  }

  private LinearLayout panel() {
    LinearLayout p = stack(false);
    p.setPadding(dp(17), dp(17), dp(17), dp(17));
    p.setBackground(Glass.panel(dp(24), Math.max(1, dp(1) / 2)));
    p.setElevation(dp(3));
    add(body, p, 18);
    return p;
  }

  @Override
  public void onCreate(Bundle b) {
    super.onCreate(b);
    Notice.channel(this);
    TaskAlerts.channel(this);
    scroll = new ScrollView(this);
    scroll.setFillViewport(true);
    scroll.setBackground(new Glass());
    scroll.setOnApplyWindowInsetsListener(
        (v, i) -> {
          if (Build.VERSION.SDK_INT >= 30) {
            Insets safe =
                i.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            scroll.setPadding(safe.left, safe.top, safe.right, safe.bottom);
          }
          return i;
        });
    body = stack(false);
    body.setPadding(dp(22), dp(25), dp(22), dp(26));
    scroll.addView(body);
    setContentView(scroll);
    render();
    if (Link.paired(this)) sync(null);
  }

  @Override
  public void onResume() {
    super.onResume();
    Updates.check(this, false);
    Link.prefs(this).registerOnSharedPreferenceChangeListener(stateListener);
    TaskService.resume(this, true);
    render();
    if (Link.paired(this)) Notice.show(this);
  }

  @Override
  public void onPause() {
    Link.prefs(this).unregisterOnSharedPreferenceChangeListener(stateListener);
    super.onPause();
  }

  @Override
  protected void onNewIntent(Intent intent) {
    super.onNewIntent(intent);
    if (Link.paired(this)) sync(null);
  }

  private TextView badge;

  void updateBadge() {
    if (badge == null) return;
    boolean newer = Updates.available(this);
    badge.setText(newer ? "新版本 " + Updates.tag(this) : "v" + BuildConfig.VERSION_NAME + "  ›");
    badge.setTextColor(newer ? mint : muted);
  }

  private void render() {
    if (isFinishing() || isDestroyed()) return;
    body.removeAllViews();
    boolean paired = Link.paired(this);
    LinearLayout header = stack(true);
    ImageView logo = new ImageView(this);
    logo.setImageResource(R.drawable.status);
    logo.setColorFilter(mint);
    header.addView(logo, dp(27), dp(27));
    TextView title = label("余量环", 24, white, true);
    title.setPadding(dp(9), 0, 0, 0);
    LinearLayout identity = stack(false);
    add(identity, title, 0);
    badge = label("", 12, muted, true);
    badge.setPadding(dp(10), 0, 0, 0);
    add(identity, badge, 3);
    updateBadge();
    identity.setOnClickListener(v -> Updates.settings(this));
    identity.setContentDescription("余量环，版本与更新设置");
    flex(header, identity);
    if (paired) header.addView(action(busy ? "同步中" : "立即同步", false, () -> sync(null)));
    add(body, header, 0);
    if (!paired) {
      TextView top = label("连接你的电脑", 27, white, true);
      add(body, top, 42);
      TextView desc = label("在通知栏查看 AI 余量，任务完成时收到提醒。", 15, muted, false);
      add(body, desc, 9);
      LinearLayout p = panel();
      ImageView preview = new ImageView(this);
      preview.setImageBitmap(RingArt.chart(new JSONObject(), false));
      preview.setAdjustViewBounds(true);
      preview.setContentDescription("Codex、Antigravity、Grok、ZCode");
      add(p, preview, 0);
      divider(p);
      step(p, "1", "接入同一局域网或 Tailscale 网络");
      step(p, "2", "在电脑端余量环点「连接手机」");
      step(p, "3", "扫描屏幕上的一次性配对码");
      add(body, action(busy ? "正在连接…" : "扫描配对码", true, this::scan), 28);
      add(body, action("从相册识别", false, this::album), 12);
      TextView privacy = label("只同步额度和任务状态，不传对话内容。", 13, muted, false);
      privacy.setGravity(Gravity.CENTER);
      add(body, privacy, 21);
    } else {
      JSONObject data = Link.current(this);
      boolean stale = Notice.stale(this, data);
      LinearLayout p = panel();
      LinearLayout row = stack(true);
      flex(row, label("订阅剩余", 16, white, true));
      row.addView(
          label(
              (stale ? "上次 " : "更新于 ") + Notice.when(data.optLong("updated")),
              12,
              stale ? Notice.COLORS[2] : muted,
              false));
      add(p, row, 0);
      ImageView chart = new ImageView(this);
      chart.setImageBitmap(RingArt.chart(data, false));
      chart.setAdjustViewBounds(true);
      chart.setContentDescription(Notice.description(data));
      add(p, chart, 18);
      LinearLayout list = panel();
      for (int i = 0; i < 4; i++) {
        if (i > 0) divider(list);
        item(list, data, i);
      }
      alertsPanel();
      if (!Notice.enabled(this)) add(body, action("允许在通知栏显示额度", false, this::notifications), 17);
      LinearLayout footer = stack(true);
      flex(
          footer,
          label(
              (stale ? "上次连接" : "已连接") + "  ·  " + Link.prefs(this).getString("host", ""),
              13,
              muted,
              false));
      TextView unlink = label("断开连接", 14, 0xffffb184, true);
      unlink.setPadding(dp(8), dp(14), 0, dp(14));
      unlink.setOnClickListener(v -> disconnect());
      footer.addView(unlink);
      add(body, footer, 12);
      add(body, label("额度约每 15 分钟同步。任务提醒独立接收。", 13, muted, false), 2);
    }
    String msg = message.isEmpty() ? Link.prefs(this).getString("error", "") : message;
    if (!msg.isEmpty()) add(body, label(msg, 14, 0xffffbc66, true), 14);
  }

  private void alertsPanel() {
    SharedPreferences prefs = Link.prefs(this);
    boolean on = TaskService.wanted(this), allowed = TaskAlerts.allowed(this);
    LinearLayout panel = panel(), header = stack(true);
    ImageView icon = new ImageView(this);
    icon.setImageResource(R.drawable.done);
    icon.setColorFilter(on && allowed ? mint : muted);
    header.addView(icon, dp(21), dp(21));
    TextView title = label("任务完成提醒", 16, white, true);
    title.setPadding(dp(8), 0, 0, 0);
    flex(header, title);
    Switch toggle = new Switch(this);
    toggle.setContentDescription("任务完成提醒");
    toggle.setChecked(on && allowed);
    toggle.setMinHeight(dp(34));
    toggle.setOnCheckedChangeListener(
        (v, checked) -> {
          if (!checked) TaskService.stop(this);
          else {
            prefs.edit().putBoolean(TaskService.ENABLED, true).remove(TaskService.CURSOR).apply();
            if (!allowed) soundSettings();
            else TaskService.resume(this, true);
          }
          render();
        });
    header.addView(toggle);
    add(panel, header, 0);
    String state =
        !allowed
            ? "需允许发送任务通知"
            : !on ? "开启后，在同一局域网内接收电脑提醒" : prefs.getString(TaskService.STATE, "正在连接电脑…");
    add(
        panel,
        label(
            state,
            13,
            state.startsWith("已连接") ? mint : !on && allowed ? muted : Notice.COLORS[2],
            false),
        6);
    if (on || !allowed) {
      String last = prefs.getString(TaskService.LAST, "");
      if (!last.isEmpty()) add(panel, label(last, 13, white, false), 8);
      LinearLayout actions = stack(true);
      flex(
          actions,
          action((TaskAlerts.audible(this) ? "提示音设置" : "开启提示音"), false, this::soundSettings));
      actions.addView(new Space(this), dp(10), 1);
      flex(
          actions,
          action(
              "测试铃声",
              false,
              () -> {
                if (!TaskAlerts.allowed(this)) {
                  soundSettings();
                  return;
                }
                try {
                  long ms = System.currentTimeMillis();
                  TaskAlerts.preview(this, ms);
                } catch (Exception e) {
                  Toast.makeText(this, "请检查通知权限", Toast.LENGTH_SHORT).show();
                }
              }));
      add(panel, actions, 15);
    }
  }

  private void soundSettings() {
    if (!getSystemService(NotificationManager.class).areNotificationsEnabled()) {
      notifications();
      return;
    }
    try {
      startActivity(
          new Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
              .putExtra(Settings.EXTRA_APP_PACKAGE, getPackageName())
              .putExtra(Settings.EXTRA_CHANNEL_ID, TaskAlerts.CHANNEL));
    } catch (ActivityNotFoundException e) {
      notifications();
    }
  }

  private void divider(LinearLayout group) {
    View line = new View(this);
    line.setBackgroundColor(0x19ffffff);
    LinearLayout.LayoutParams l = new LinearLayout.LayoutParams(-1, dp(1));
    l.topMargin = dp(14);
    l.bottomMargin = dp(14);
    group.addView(line, l);
  }

  private void step(LinearLayout parent, String n, String text) {
    LinearLayout r = stack(true);
    TextView tag = label(n, 14, mint, true);
    tag.setGravity(Gravity.CENTER);
    tag.setBackground(rounded(0x205cebb8, 14));
    r.addView(tag, dp(27), dp(27));
    TextView sentence = label(text, 15, white, false);
    sentence.setPadding(dp(12), 0, 0, 0);
    flex(r, sentence);
    add(parent, r, 11);
  }

  private void item(LinearLayout parent, JSONObject data, int i) {
    JSONObject p = Notice.provider(data, i), first = Notice.primary(p);
    JSONArray all = p.optJSONArray("windows");
    int color = Notice.COLORS[i];
    LinearLayout r = stack(true);
    ImageView symbol = new ImageView(this);
    symbol.setImageResource(
        new int[] {R.drawable.codex, R.drawable.antigravity, R.drawable.grok, R.drawable.zcode}[i]);
    symbol.setColorFilter(color);
    symbol.setPadding(dp(7), dp(7), dp(7), dp(7));
    symbol.setBackground(rounded((color & 0x00ffffff) | 0x21_000000, 12));
    r.addView(symbol, dp(35), dp(35));
    LinearLayout text = stack(false);
    text.setPadding(dp(12), 0, dp(4), 0);
    add(text, label(Notice.NAMES[i], 16, white, true), 0);
    String sub = p.optString("detail", "等待同步");
    if ("setup".equals(p.optString("status")) || "auth".equals(p.optString("status")))
      sub = "电脑端 · " + sub;
    if (first.has("left"))
      sub = ("stale".equals(p.optString("status")) ? "上次 · " : "") + first.optString("label");
    else if (all != null && all.length() > 0) sub = "等待电脑更新";
    add(text, label(sub, 12, muted, false), 5);
    flex(r, text);
    LinearLayout side = stack(false);
    side.setGravity(Gravity.END);
    TextView percent = label(Notice.left(p), 19, color, true);
    percent.setGravity(Gravity.END);
    add(side, percent, 0);
    if (first.optLong("reset") > 0)
      add(side, label(Notice.when(first.optLong("reset")) + " 重置", 11, muted, false), 5);
    r.addView(side);
    if (all != null && all.length() > 0) {
      TextView more = label(expanded == i ? "⌃" : "›", 20, muted, false);
      more.setPadding(dp(10), 0, 0, 0);
      r.addView(more);
    }
    r.setOnClickListener(
        v -> {
          expanded = expanded == i ? -1 : i;
          render();
        });
    add(parent, r, 0);
    if (expanded != i) return;
    if (all == null || all.length() == 0) {
      add(parent, label("请在电脑端打开余量环的额度来源设置，然后重新同步。", 13, muted, false), 13);
      return;
    }
    for (int n = 0; n < all.length(); n++) {
      JSONObject w = all.optJSONObject(n);
      if (w == null) continue;
      long reset = w.optLong("reset");
      boolean current = reset == 0 || reset > System.currentTimeMillis() / 1000;
      LinearLayout detail = stack(true);
      flex(detail, label(w.optString("label"), 13, white, false));
      detail.addView(
          label(
              (reset > 0 ? Notice.when(reset) + "  " : "")
                  + (current ? w.optInt("left") + "%" : "待更新"),
              12,
              color,
              true));
      add(parent, detail, 15);
      ProgressBar bar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
      bar.setProgressTintList(android.content.res.ColorStateList.valueOf(color));
      bar.setProgress(current ? w.optInt("left") : 0);
      add(parent, bar, 5);
    }
  }

  private void sync(String qr) {
    if (busy) return;
    busy = true;
    message = "";
    render();
    Link.io.execute(
        () -> {
          String result = Link.sync(getApplicationContext(), qr);
          runOnUiThread(
              () -> {
                busy = false;
                message = result;
                if (result.isEmpty() && hasWindowFocus()) TaskService.resume(this, true);
                render();
                if (qr != null && result.isEmpty() && !Notice.enabled(this)) notifications();
                if (!result.isEmpty()) Toast.makeText(this, result, Toast.LENGTH_LONG).show();
              });
        });
  }

  private void notifications() {
    if (Build.VERSION.SDK_INT >= 33
        && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
            != PackageManager.PERMISSION_GRANTED
        && !Link.prefs(this).getBoolean("asked", false)) {
      Link.prefs(this).edit().putBoolean("asked", true).apply();
      requestPermissions(new String[] {Manifest.permission.POST_NOTIFICATIONS}, 4);
    } else
      startActivity(
          new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
              .putExtra(Settings.EXTRA_APP_PACKAGE, getPackageName()));
  }

  private void disconnect() {
    if (busy) return;
    new AlertDialog.Builder(this)
        .setTitle("断开连接？")
        .setMessage("清除此手机上的额度和配对信息。下次连接需要重新扫码。")
        .setPositiveButton(
            "断开",
            (d, i) -> {
              busy = true;
              Link.io.execute(
                  () -> {
                    Link.disconnect(this);
                    runOnUiThread(
                        () -> {
                          busy = false;
                          message = "";
                          render();
                        });
                  });
            })
        .setNegativeButton("取消", null)
        .show();
  }

  private void scan() {
    if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED)
      startActivityForResult(new Intent(this, ScanActivity.class), 2);
    else requestPermissions(new String[] {Manifest.permission.CAMERA}, 1);
  }

  private void album() {
    startActivityForResult(
        new Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("image/*"),
        3);
  }

  @Override
  public void onRequestPermissionsResult(int code, String[] perms, int[] result) {
    super.onRequestPermissionsResult(code, perms, result);
    if (code == 1) {
      if (result.length > 0 && result[0] == PackageManager.PERMISSION_GRANTED) scan();
      else {
        message = "未允许相机访问，也可以从相册识别配对码";
        render();
      }
    } else {
      TaskService.resume(this, true);
      Notice.show(this);
      render();
    }
  }

  @Override
  protected void onActivityResult(int code, int result, Intent data) {
    super.onActivityResult(code, result, data);
    if (result != RESULT_OK || data == null) return;
    if (code == 2) sync(data.getStringExtra("qr"));
    if (code == 3 && data.getData() != null) {
      Link.io.execute(
          () -> {
            String parsed;
            try {
              parsed = ScanActivity.readImage(this, data.getData());
            } catch (Exception e) {
              parsed = null;
            }
            String qr = parsed;
            runOnUiThread(
                () -> {
                  if (qr != null) sync(qr);
                  else {
                    message = "未能识别配对码，请选择清晰的图片";
                    render();
                  }
                });
          });
    }
  }
}
