package com.orzcat.quotaring;

import android.content.Context;
import android.net.*;
import java.net.InetAddress;
import java.net.UnknownHostException;

// Select only the physical LAN that actually owns a direct route to this peer.
// No process-wide binding. Internet traffic and mesh addresses use the OS route.
final class Routes {
  static Network direct(Context c, String host) {
    if (host.startsWith("100.")) return null;
    try {
      InetAddress dst = InetAddress.getByName(host);
      ConnectivityManager cm = c.getSystemService(ConnectivityManager.class);
      for (Network n : cm.getAllNetworks()) {
        NetworkCapabilities cap = cm.getNetworkCapabilities(n);
        if (cap == null
            || cap.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
            || !cap.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            || !(cap.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
                || cap.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET))) continue;
        LinkProperties links = cm.getLinkProperties(n);
        if (links == null) continue;
        for (RouteInfo route : links.getRoutes()) {
          if (!route.isDefaultRoute() && !route.hasGateway() && route.matches(dst)) return n;
        }
      }
    } catch (UnknownHostException | SecurityException ignored) {
    }
    return null;
  }

  static String help(Context c) {
    ConnectivityManager cm = c.getSystemService(ConnectivityManager.class);
    NetworkCapabilities caps = cm.getNetworkCapabilities(cm.getActiveNetwork());
    if (Link.prefs(c).getString("host", "").startsWith("100."))
      return "请确认两端已连接同一个 Tailscale 网络，并允许访问电脑 47971 端口";
    if (caps != null && caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN))
      return "请在 VPN 中允许局域网访问或为余量环设置分流，并确认两端在同一网络";
    return "电脑离线，请检查电脑端服务和网络连接";
  }
}
