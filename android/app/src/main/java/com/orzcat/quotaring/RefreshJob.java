package com.orzcat.quotaring;

import android.app.job.*;
import android.content.*;
import java.util.concurrent.Future;

public final class RefreshJob extends JobService {
  private static final int ID = 471;
  private Future<?> task;

  public static void schedule(Context c) {
    JobScheduler scheduler = c.getSystemService(JobScheduler.class);
    JobInfo job =
        new JobInfo.Builder(ID, new ComponentName(c, RefreshJob.class))
            .setPeriodic(15 * 60 * 1000L)
            .setPersisted(true)
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .build();
    scheduler.schedule(job);
  }

  static void stop(Context c) {
    c.getSystemService(JobScheduler.class).cancel(ID);
  }

  @Override
  public boolean onStartJob(JobParameters params) {
    task =
        Link.io.submit(
            () -> {
              try {
                Link.sync(this, null);
                if (!Thread.currentThread().isInterrupted()) Updates.fetch(this, false);
              } finally {
                if (!Thread.currentThread().isInterrupted()) jobFinished(params, false);
              }
            });
    return true;
  }

  @Override
  public boolean onStopJob(JobParameters params) {
    if (task != null) task.cancel(true);
    return true;
  }
}
