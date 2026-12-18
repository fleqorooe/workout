package io.github.fleqorooe.workout;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.graphics.drawable.Icon;
import android.media.AudioAttributes;
import android.media.Ringtone;
import android.media.RingtoneManager;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import android.os.VibrationEffect;
import android.os.Vibrator;

import org.json.JSONException;
import org.json.JSONObject;

/**
 * 운동하는 동안 잠금화면과 상태창에 계속 떠 있는 알림을 맡는다.
 * 무엇을 보여 줄지는 화면 쪽이 정해서 보내 주고, 여기서는 그대로 보여 주면서
 * 휴식 시간만 스스로 1초마다 줄여 나가다가 끝나면 알려 준다.
 */
public class WorkoutService extends Service {
    static WorkoutService instance;
    static JSONObject state;

    private static final int NID = 1;
    private static final int NID_ALERT = 2;
    private static final String CH_STATUS = "workout_status";
    private static final String CH_ALERT = "rest_end";
    private static final int COLOR = 0xFF0068D6;

    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable tick = new Runnable() {
        @Override
        public void run() {
            show();
        }
    };
    private NotificationManager nm;
    private PowerManager.WakeLock wakeLock;
    private Ringtone ringtone;
    private boolean foreground;
    private long heldFor;
    private long rungFor;

    /** 화면 쪽이 보낸 새 상태를 받는다. 빈 글자면 운동이 없다는 뜻이다. */
    static void apply(MainActivity activity, String json) {
        JSONObject parsed = null;
        if (json != null && json.length() > 0) {
            try {
                parsed = new JSONObject(json);
            } catch (JSONException e) {
                parsed = null;
            }
        }
        state = parsed;
        if (parsed == null) {
            if (instance != null) {
                instance.shutdown();
            }
            return;
        }
        activity.ensureNotifPermission();
        if (instance != null) {
            instance.show();
            return;
        }
        try {
            activity.startForegroundService(new Intent(activity, WorkoutService.class));
        } catch (Exception e) {
            // 앱이 뒤에 있을 때는 시작할 수 없다. 앱이 다시 앞에 오면 화면 쪽이 상태를 다시 보낸다.
        }
    }

    static void refresh() {
        if (instance != null && state != null) {
            instance.show();
        }
    }

    @Override
    public void onCreate() {
        super.onCreate();
        instance = this;
        nm = (NotificationManager) getSystemService(NOTIFICATION_SERVICE);

        NotificationChannel status = new NotificationChannel(CH_STATUS, "운동 진행", NotificationManager.IMPORTANCE_DEFAULT);
        status.setDescription("운동하는 동안 지금 할 세트와 남은 휴식 시간을 보여 줘요.");
        status.setSound(null, null);
        status.enableVibration(false);
        status.setShowBadge(false);
        status.setLockscreenVisibility(Notification.VISIBILITY_PUBLIC);
        nm.createNotificationChannel(status);

        NotificationChannel alert = new NotificationChannel(CH_ALERT, "휴식 끝 알림", NotificationManager.IMPORTANCE_HIGH);
        alert.setDescription("휴식이 끝나면 알려 줘요.");
        alert.setSound(null, null);
        alert.enableVibration(false);
        alert.setShowBadge(false);
        alert.setLockscreenVisibility(Notification.VISIBILITY_PUBLIC);
        nm.createNotificationChannel(alert);

        PowerManager pm = (PowerManager) getSystemService(POWER_SERVICE);
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "workout:rest");
        wakeLock.setReferenceCounted(false);
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        foreground = false;
        if (state == null) {
            // 시작을 요청한 뒤에는 알림을 반드시 한 번 올려야 해서, 올렸다가 바로 내린다.
            try {
                startForeground(NID, base(CH_STATUS, "운동 루틴", "").build());
            } catch (Exception e) {
                // 앱이 뒤로 간 사이라면 올릴 수 없다
            }
            shutdown();
            return START_NOT_STICKY;
        }
        show();
        return START_NOT_STICKY;
    }

    /** 지금 상태에 맞는 알림을 올리고, 휴식 중이면 1초 뒤에 다시 부른다. */
    void show() {
        handler.removeCallbacks(tick);
        JSONObject p = state;
        if (p == null) {
            shutdown();
            return;
        }
        long now = System.currentTimeMillis();
        long end = p.optLong("restEnd", 0);
        Notification.Builder b;
        if (end > now) {
            long left = (end - now + 999) / 1000;
            int total = (int) Math.max(1, Math.round(p.optDouble("restTotal", (double) left)));
            int passed = (int) Math.max(0, Math.min(total, total - left));
            if (heldFor != end) {
                heldFor = end;
                nm.cancel(NID_ALERT);
                wakeLock.acquire(end - now + 10000);
            }
            b = base(CH_STATUS, "휴식 " + clock(left) + " 남음", p.optString("rt", ""));
            b.setOngoing(true).setOnlyAlertOnce(true).setProgress(total, passed, false);
            b.addAction(action("넘기기", "skip", 11));
            b.addAction(action("+15초", "add15", 12));
            post(b.build());
            handler.postDelayed(tick, ((end - now - 1) % 1000) + 1);
        } else {
            if (end > 0 && end != rungFor && now - end < 5000) {
                rungFor = end;
                ring(p);
            }
            if (heldFor != 0) {
                heldFor = 0;
                wakeLock.acquire(4000);
            }
            b = base(CH_STATUS, p.optString("t", "운동 중"), p.optString("x", ""));
            b.setOngoing(true).setOnlyAlertOnce(true);
            if (p.optBoolean("check", false)) {
                b.addAction(action("세트 완료", "check", 10));
            }
            post(b.build());
        }
    }

    private void post(Notification n) {
        try {
            if (!foreground) {
                startForeground(NID, n);
                foreground = true;
            } else {
                nm.notify(NID, n);
            }
        } catch (Exception e) {
            // 알림을 올릴 수 없는 상태면 조용히 넘어간다
        }
    }

    /** 휴식이 끝났다고 따로 알린다. 잠깐 떴다가 사라지고, 계속 떠 있는 알림은 그대로 남는다. */
    private void ring(JSONObject p) {
        try {
            Notification.Builder b = base(CH_ALERT, "휴식 끝, 시작하세요", p.optString("at", ""));
            b.setAutoCancel(true).setCategory(Notification.CATEGORY_ALARM).setTimeoutAfter(12000);
            nm.notify(NID_ALERT, b.build());
        } catch (Exception e) {
            // 알림이 꺼져 있어도 진동과 소리는 낸다
        }
        if (p.optBoolean("vibrate", true)) {
            try {
                Vibrator vibrator = (Vibrator) getSystemService(VIBRATOR_SERVICE);
                if (vibrator != null && vibrator.hasVibrator()) {
                    vibrator.vibrate(
                            VibrationEffect.createWaveform(new long[]{0, 300, 150, 300, 150, 500}, -1),
                            new AudioAttributes.Builder()
                                    .setUsage(AudioAttributes.USAGE_ALARM)
                                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                                    .build());
                }
            } catch (Exception e) {
                // 진동을 못 내도 알림은 남는다
            }
        }
        if (p.optBoolean("sound", true)) {
            try {
                if (ringtone != null && ringtone.isPlaying()) {
                    ringtone.stop();
                }
                ringtone = RingtoneManager.getRingtone(getApplicationContext(),
                        RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION));
                if (ringtone != null) {
                    ringtone.setAudioAttributes(new AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_NOTIFICATION_EVENT)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build());
                    ringtone.play();
                }
            } catch (Exception e) {
                // 소리를 못 내도 알림은 남는다
            }
        }
    }

    /** 알림의 공통 모양. 계속 떠 있는 알림과 휴식 끝 알림은 서로 다른 묶음에 두어, 하나로 접혀 단추가 가려지지 않게 한다. */
    private Notification.Builder base(String channel, String title, String text) {
        Intent open = new Intent(this, MainActivity.class);
        open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        PendingIntent openApp = PendingIntent.getActivity(this, 0, open,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        Notification.Builder b = new Notification.Builder(this, channel)
                .setSmallIcon(R.drawable.ic_stat)
                .setColor(COLOR)
                .setContentTitle(title)
                .setContentText(text)
                .setContentIntent(openApp)
                .setShowWhen(false)
                .setGroup(channel)
                .setVisibility(Notification.VISIBILITY_PUBLIC);
        if (Build.VERSION.SDK_INT >= 31) {
            b.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE);
        }
        return b;
    }

    private Notification.Action action(String label, String name, int code) {
        Intent intent = new Intent(this, ActionReceiver.class);
        intent.setAction(ActionReceiver.PREFIX + name);
        PendingIntent pending = PendingIntent.getBroadcast(this, code, intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        return new Notification.Action.Builder(Icon.createWithResource(this, R.drawable.ic_stat), label, pending).build();
    }

    private static String clock(long seconds) {
        long m = seconds / 60;
        long s = seconds % 60;
        return m + ":" + (s < 10 ? "0" : "") + s;
    }

    /** 알림을 내리고 서비스를 끝낸다. */
    void shutdown() {
        handler.removeCallbacksAndMessages(null);
        heldFor = 0;
        try {
            if (wakeLock != null && wakeLock.isHeld()) {
                wakeLock.release();
            }
        } catch (Exception e) {
            // 이미 풀려 있으면 그대로 둔다
        }
        try {
            nm.cancel(NID_ALERT);
        } catch (Exception e) {
            // 없으면 그대로 둔다
        }
        stopForeground(STOP_FOREGROUND_REMOVE);
        foreground = false;
        stopSelf();
    }

    @Override
    public void onTaskRemoved(Intent rootIntent) {
        // 최근 앱 목록에서 앱을 밀어 닫으면 알림도 내린다. 운동 기록은 앱에 남아 있어 다시 열면 이어진다.
        state = null;
        shutdown();
        super.onTaskRemoved(rootIntent);
    }

    @Override
    public void onDestroy() {
        handler.removeCallbacksAndMessages(null);
        try {
            if (wakeLock != null && wakeLock.isHeld()) {
                wakeLock.release();
            }
        } catch (Exception e) {
            // 이미 풀려 있으면 그대로 둔다
        }
        if (instance == this) {
            instance = null;
        }
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }
}
