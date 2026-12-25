package io.neuropal.reader

import android.content.Context
import android.view.KeyEvent
import expo.modules.core.interfaces.Package
import expo.modules.core.interfaces.ReactActivityHandler

class NpReaderPackage : Package {
  override fun createReactActivityHandlers(activityContext: Context?): List<ReactActivityHandler> = listOf(Keys)
}

// Keys nobody on the screen wanted, before Android uses them itself: the volume
// keys turn pages where the person asked for that, and a hardware keyboard's keys
// work wherever the focus is.
object Keys : ReactActivityHandler {
  var volume = false
  var letters = false
  var tell: ((key: String, shift: Boolean) -> Unit)? = null

  private fun nameOf(code: Int): String? = when (code) {
    KeyEvent.KEYCODE_VOLUME_DOWN -> if (volume) "PageDown" else null
    KeyEvent.KEYCODE_VOLUME_UP -> if (volume) "PageUp" else null
    else -> if (letters) LETTERS[code] else null
  }

  override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
    val key = nameOf(keyCode) ?: return false
    if (event != null && (event.isCtrlPressed || event.isAltPressed || event.isMetaPressed)) return false
    if (event == null || event.repeatCount == 0) tell?.invoke(key, event?.isShiftPressed == true)
    return true
  }

  // The other half of a press that was ours: else the volume still changes.
  override fun onKeyUp(keyCode: Int, event: KeyEvent?): Boolean = nameOf(keyCode) != null

  private val LETTERS = mapOf(
    KeyEvent.KEYCODE_DPAD_RIGHT to "ArrowRight",
    KeyEvent.KEYCODE_DPAD_LEFT to "ArrowLeft",
    KeyEvent.KEYCODE_DPAD_DOWN to "ArrowDown",
    KeyEvent.KEYCODE_DPAD_UP to "ArrowUp",
    KeyEvent.KEYCODE_PAGE_DOWN to "PageDown",
    KeyEvent.KEYCODE_PAGE_UP to "PageUp",
    KeyEvent.KEYCODE_MOVE_HOME to "Home",
    KeyEvent.KEYCODE_MOVE_END to "End",
    KeyEvent.KEYCODE_ENTER to "Enter",
    KeyEvent.KEYCODE_SPACE to " ",
    KeyEvent.KEYCODE_SLASH to "/",
    KeyEvent.KEYCODE_B to "b",
    KeyEvent.KEYCODE_D to "d",
    KeyEvent.KEYCODE_F to "f",
    KeyEvent.KEYCODE_R to "r",
    KeyEvent.KEYCODE_S to "s",
    KeyEvent.KEYCODE_T to "t",
  )
}
