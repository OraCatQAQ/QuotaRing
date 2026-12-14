package com.orzcat.quotaring;

import android.content.*;
import android.net.Uri;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.security.*;
import java.security.cert.CertificateException;
import java.security.cert.X509Certificate;
import java.util.*;
import java.util.concurrent.*;
import javax.crypto.*;
import javax.crypto.spec.GCMParameterSpec;
import javax.net.ssl.*;
import org.json.*;

final class Link {
  static final ExecutorService io = Executors.newSingleThreadExecutor();
  static final String KEY = "QuotaRingLink";

  static SharedPreferences prefs(Context c) {
    return c.getSharedPreferences("bridge", 0);
  }

  static boolean paired(Context c) {
    return prefs(c).contains("link");
  }

  static JSONObject current(Context c) {
    try {
      return new JSONObject(prefs(c).getString("snapshot", "{}"));
    } catch (Exception ex) {
      return new JSONObject();
    }
  }

  private static SecretKey secret() throws Exception {
    KeyStore ks = KeyStore.getInstance("AndroidKeyStore");
    ks.load(null);
    if (ks.containsAlias(KEY)) return (SecretKey) ks.getKey(KEY, null);
    KeyGenerator gen = KeyGenerator.getInstance("AES", "AndroidKeyStore");
    gen.init(
        new KeyGenParameterSpec.Builder(
                KEY, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .build());
    return gen.generateKey();
  }

  private static String seal(JSONObject value) throws Exception {
    Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
    cipher.init(Cipher.ENCRYPT_MODE, secret());
    byte[] data = cipher.doFinal(value.toString().getBytes(StandardCharsets.UTF_8));
    return Base64.encodeToString(cipher.getIV(), Base64.NO_WRAP)
        + "."
        + Base64.encodeToString(data, Base64.NO_WRAP);
  }

  private static JSONObject open(Context c) throws Exception {
    String[] pair = prefs(c).getString("link", "").split("\\.");
    Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
    cipher.init(
        Cipher.DECRYPT_MODE, secret(), new GCMParameterSpec(128, Base64.decode(pair[0], 0)));
    return new JSONObject(
        new String(cipher.doFinal(Base64.decode(pair[1], 0)), StandardCharsets.UTF_8));
  }

  private static boolean local(String host) {
    if (host == null || !host.matches("[0-9]{1,3}(\\.[0-9]{1,3}){3}")) return false;
    String[] a = host.split("\\.");
    for (String n : a)
      if (Integer.parseInt(n) > 255 || (n.startsWith("0") && n.length() != 1)) return false;
    int b = Integer.parseInt(a[1]);
    return a[0].equals("100") && b >= 64 && b < 128
        || a[0].equals("10")
        || a[0].equals("192") && b == 168
        || a[0].equals("172") && b >= 16 && b <= 31;
  }

  private static JSONObject parse(String text) throws Exception {
    if (text.length() > 512) throw new IllegalArgumentException();
    Uri uri = Uri.parse(text);
    String host = uri.getQueryParameter("host"),
        pin = uri.getQueryParameter("pin"),
        code = uri.getQueryParameter("code");
    if (!"qring".equals(uri.getScheme())
        || !"pair".equals(uri.getAuthority())
        || !local(host)
        || !"47971".equals(uri.getQueryParameter("port"))
        || pin == null
        || !pin.matches("[0-9a-f]{64}")
        || code == null
        || !code.matches("[a-zA-Z0-9_-]{32}")) throw new IllegalArgumentException();
    return new JSONObject().put("host", host).put("pin", pin).put("token", code);
  }

  private static boolean matches(java.security.cert.Certificate cert, String pin) {
    try {
      byte[] hash = MessageDigest.getInstance("SHA-256").digest(cert.getEncoded());
      StringBuilder b = new StringBuilder();
      for (byte v : hash) b.append(String.format(Locale.ROOT, "%02x", v & 255));
      return b.toString().equals(pin);
    } catch (GeneralSecurityException e) {
      return false;
    }
  }

  static final class Denied extends IOException {}

  static final class NeedsUpdate extends IOException {}

  static JSONObject taskPage(Context c, long cursor, boolean wait) throws Exception {
    return request(c, open(c), "tasks", cursor, wait);
  }

  private static JSONObject request(
      Context context, JSONObject config, String path, long cursor, boolean wait) throws Exception {
    boolean pairing = path.equals("pair");
    String host = config.getString("host"), pin = config.getString("pin");
    X509TrustManager trust =
        new X509TrustManager() {
          public void checkClientTrusted(X509Certificate[] c, String auth)
              throws CertificateException {
            throw new CertificateException();
          }

          public X509Certificate[] getAcceptedIssuers() {
            return new X509Certificate[0];
          }

          public void checkServerTrusted(X509Certificate[] c, String auth)
              throws CertificateException {
            if (c == null || c.length == 0 || !matches(c[0], pin))
              throw new CertificateException("pin");
            c[0].checkValidity();
          }
        };
    SSLContext ssl = SSLContext.getInstance("TLS");
    ssl.init(null, new TrustManager[] {trust}, null);
    URL url = new URL("https://" + host + ":47971/v1/" + path);
    android.net.Network local = Routes.direct(context, host);
    if (local != null) {
      try {
        return send(
            config,
            path,
            cursor,
            wait,
            host,
            pin,
            pairing,
            ssl,
            (HttpsURLConnection) local.openConnection(url, Proxy.NO_PROXY));
      } catch (Denied | NeedsUpdate | SSLException hardFailure) {
        throw hardFailure;
      } catch (IOException | SecurityException ignored) {
        // Routes can change under us. Retry with the system route and the same pin.
      }
    }
    return send(
        config,
        path,
        cursor,
        wait,
        host,
        pin,
        pairing,
        ssl,
        (HttpsURLConnection) url.openConnection(Proxy.NO_PROXY));
  }

  private static JSONObject send(
      JSONObject config,
      String path,
      long cursor,
      boolean wait,
      String host,
      String pin,
      boolean pairing,
      SSLContext ssl,
      HttpsURLConnection conn)
      throws Exception {
    conn.setSSLSocketFactory(ssl.getSocketFactory());
    conn.setHostnameVerifier(
        (h, s) -> {
          try {
            return host.equals(h) && matches(s.getPeerCertificates()[0], pin);
          } catch (SSLPeerUnverifiedException x) {
            return false;
          }
        });
    conn.setInstanceFollowRedirects(false);
    conn.setUseCaches(false);
    conn.setConnectTimeout(4000);
    conn.setReadTimeout(wait ? 39000 : 4200);
    if (cursor > 0) conn.setRequestProperty("X-QuotaRing-Cursor", Long.toString(cursor));
    if (wait) conn.setRequestProperty("X-QuotaRing-Wait", "1");
    conn.setRequestMethod(pairing ? "POST" : "GET");
    conn.setRequestProperty("Authorization", "Bearer " + config.getString("token"));
    try {
      int code = conn.getResponseCode();
      if (code == 401) throw new Denied();
      if (code == 404) throw new NeedsUpdate();
      if (code != 200) throw new IOException();
      try (InputStream in = conn.getInputStream();
          ByteArrayOutputStream out = new ByteArrayOutputStream()) {
        byte[] bytes = new byte[4096];
        for (int n; (n = in.read(bytes)) != -1; ) {
          if (out.size() + n > 64000) throw new IOException();
          out.write(bytes, 0, n);
        }
        return new JSONObject(out.toString("UTF-8"));
      }
    } finally {
      conn.disconnect();
    }
  }

  // Access is serialized on io so an old refresh cannot overwrite a replacement link.
  static String sync(Context c, String qr) {
    boolean pairing = qr != null;
    if (!pairing && !paired(c)) return "请先连接电脑";
    String error;
    try {
      JSONObject config = pairing ? parse(qr) : open(c);
      JSONObject response = request(c, config, pairing ? "pair" : "quota", 0, false);
      JSONObject snapshot = pairing ? response.getJSONObject("snapshot") : response;
      if (snapshot.getJSONArray("providers").length() != 4) throw new JSONException("providers");
      SharedPreferences.Editor edit = prefs(c).edit();
      if (pairing) {
        String token = response.getString("token");
        if (!token.matches("[a-zA-Z0-9_-]{32}")) throw new JSONException("token");
        edit.putString("link", seal(config.put("token", token)))
            .putString("host", config.getString("host"));
      }
      edit.putString("snapshot", snapshot.toString()).remove("error").apply();
      if (pairing) RefreshJob.schedule(c);
      Notice.show(c);
      return "";
    } catch (Denied d) {
      if (!pairing) {
        disconnect(c);
        return "连接已撤销，请重新扫码";
      }
      return "配对码已过期或已被使用，请在电脑上换一个码";
    } catch (SSLException ex) {
      error = "证书不匹配，请确认连接的是原来的电脑";
    } catch (IOException ex) {
      error = Routes.help(c);
    } catch (IllegalArgumentException | JSONException ex) {
      error = "请使用余量环电脑端的配对码";
    } catch (Exception ex) {
      error = "无法读取配对信息，请重新扫码";
    }
    if (!pairing) {
      prefs(c).edit().putString("error", error).apply();
      Notice.show(c);
    }
    return error;
  }

  static void disconnect(Context c) {
    TaskService.stop(c);
    prefs(c).edit().clear().apply();
    RefreshJob.stop(c);
    c.getSystemService(android.app.NotificationManager.class).cancelAll();
  }
}
