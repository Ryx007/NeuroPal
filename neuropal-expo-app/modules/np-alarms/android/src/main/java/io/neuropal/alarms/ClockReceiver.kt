package io.neuropal.alarms

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import kotlin.concurrent.thread

// Another time zone, or the clock was set. An alarm in Android is a moment, and
// expo-notifications works out the moment of "every day at 8" only when it is
// set and when the phone starts: after a flight the first medicine alarm would
// come at 8 o'clock of the place that was left. This has the library work all of
// them out again, whether the app is open or not.
//
// By name, because the library comes compiled and is no project of this build to
// depend on. Should a later version call it differently, the app sets the alarms
// again at its next start (src/services/alarms.js).
class ClockReceiver : BroadcastReceiver() {
  override fun onReceive(context: Context, intent: Intent) {
    if (intent.action != Intent.ACTION_TIMEZONE_CHANGED && intent.action != Intent.ACTION_TIME_CHANGED) return
    val app = context.applicationContext
    val pending = goAsync()
    thread {
      try {
        val delegate = Class.forName("expo.modules.notifications.service.delegates.ExpoSchedulingDelegate")
        delegate.getMethod("setupScheduledNotifications").invoke(delegate.getConstructor(Context::class.java).newInstance(app))
      } catch (e: Exception) {
        Log.w("NpAlarms", "The alarms keep the old time until the app is opened", e)
      } finally {
        pending.finish()
      }
    }
  }
}
