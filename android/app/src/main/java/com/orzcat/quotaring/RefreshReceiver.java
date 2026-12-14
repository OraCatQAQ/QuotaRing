package com.orzcat.quotaring;

import android.content.*;

public final class RefreshReceiver extends BroadcastReceiver {
  @Override
  public void onReceive(Context c, Intent intent) {
    PendingResult done = goAsync();
    Link.io.execute(
        () -> {
          try {
            if (Intent.ACTION_MY_PACKAGE_REPLACED.equals(intent.getAction())
                || Intent.ACTION_BOOT_COMPLETED.equals(intent.getAction())) {
              // Rebuild the old notification in place, even when the computer is asleep.
              if (Link.paired(c)) {
                Notice.channel(c);
                Notice.show(c);
                TaskService.resume(c, false);
              }
            } else {
              Link.sync(c, null);
            }
          } finally {
            done.finish();
          }
        });
  }
}
