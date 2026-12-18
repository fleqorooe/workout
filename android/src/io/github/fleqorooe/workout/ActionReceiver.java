package io.github.fleqorooe.workout;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** 알림에 달린 단추(세트 완료, 넘기기, +15초)가 눌리면 불린다. */
public class ActionReceiver extends BroadcastReceiver {
    static final String PREFIX = "io.github.fleqorooe.workout.action.";

    @Override
    public void onReceive(Context context, Intent intent) {
        String action = intent == null ? null : intent.getAction();
        if (action == null || !action.startsWith(PREFIX)) {
            return;
        }
        MainActivity activity = MainActivity.instance;
        if (activity != null) {
            activity.nativeAct(action.substring(PREFIX.length()));
        }
    }
}
