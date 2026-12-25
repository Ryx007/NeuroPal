package io.neuropal.alarms

import android.app.AlarmManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.text.format.DateFormat
import expo.modules.kotlin.exception.Exceptions
import expo.modules.kotlin.modules.Module
import expo.modules.kotlin.modules.ModuleDefinition
import java.util.TimeZone

// Since Android 12 an app rings to the minute only when the person allows it in
// "Alarms & reminders"; without it an alarm can come up to an hour late.
// expo-notifications uses the permission when it is there but can't say whether
// it is, nor open the page: src/services/alarms.js needs both. And whether the
// phone writes 14:05 or 2:05 pm, which its language doesn't tell (utils/time.js).
// And the time zone the phone is in now, which the JavaScript engine learns only
// when it starts (services/timeZone.js).
class NpAlarmsModule : Module() {
  private val context: Context
    get() = appContext.reactContext ?: throw Exceptions.ReactContextLost()

  override fun definition() = ModuleDefinition {
    Name("NpAlarms")

    Function("allowed") {
      Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
        (context.getSystemService(Context.ALARM_SERVICE) as AlarmManager).canScheduleExactAlarms()
    }

    Function("uses24Hours") {
      DateFormat.is24HourFormat(context)
    }

    Function("zone") {
      TimeZone.getDefault().id
    }

    Function("openSettings") {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        val page = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:${context.packageName}"))
        context.startActivity(page.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
      }
    }
  }
}
