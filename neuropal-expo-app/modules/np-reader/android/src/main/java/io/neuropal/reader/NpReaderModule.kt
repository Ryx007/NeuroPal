package io.neuropal.reader

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.view.WindowManager
import expo.modules.kotlin.exception.Exceptions
import expo.modules.kotlin.modules.Module
import expo.modules.kotlin.modules.ModuleDefinition

// What the reader needs of the phone and nothing in the app has yet
// (src/reader/device.js): a voice that goes on with the screen off, page turns by
// the volume keys, the screen's brightness, the clipboard, the dictionary.
class NpReaderModule : Module() {
  private val context: Context
    get() = appContext.reactContext ?: throw Exceptions.ReactContextLost()

  override fun definition() = ModuleDefinition {
    Name("NpReader")

    Events("onCommand", "onKey")

    OnCreate {
      ReadingService.tell = { command -> sendEvent("onCommand", mapOf("command" to command)) }
      Keys.tell = { key, shift -> sendEvent("onKey", mapOf("key" to key, "shift" to shift)) }
    }

    OnDestroy {
      ReadingService.tell = null
      Keys.tell = null
      Keys.volume = false
      Keys.letters = false
      appContext.reactContext?.let { ReadingService.stop(it) }
    }

    Function("voice") { title: String, chapter: String, playing: Boolean ->
      ReadingService.show(context, title, chapter, playing)
    }

    Function("quiet") {
      ReadingService.stop(context)
    }

    Function("keys") { volume: Boolean, letters: Boolean ->
      Keys.volume = volume
      Keys.letters = letters
    }

    // brightness 0…1 for this window only, below 0 the phone's own.
    Function("screen") { brightness: Double, awake: Boolean ->
      val activity = appContext.currentActivity
      activity?.runOnUiThread {
        val window = activity.window
        val look = window.attributes
        look.screenBrightness = if (brightness < 0) WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE else brightness.toFloat().coerceIn(0.01f, 1f)
        window.attributes = look
        if (awake) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
      }
      Unit
    }

    Function("copy") { text: String ->
      val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
      clipboard.setPrimaryClip(ClipData.newPlainText("NeuroPal", text))
      true
    }

    Function("lookUp") { text: String ->
      val ask = Intent(Intent.ACTION_PROCESS_TEXT)
        .setType("text/plain")
        .putExtra(Intent.EXTRA_PROCESS_TEXT, text)
        .putExtra(Intent.EXTRA_PROCESS_TEXT_READONLY, true)
      context.startActivity(Intent.createChooser(ask, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
  }
}
