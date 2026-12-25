package io.neuropal.reader

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.util.Log

// While the voice reads: a foreground service, so that Android lets the app go on
// with the screen off, and a media session with its notification: the title, the
// chapter, play and pause, a sentence back and forward. A headset's buttons and a
// phone call come through it too. It speaks nothing itself: the words come from
// src/services/tts.js, and what is pressed here goes there (`tell`).
//
// The phone's speech engine plays the sound, not this app, and Android gives a
// headset's buttons to the app that played last. So this app plays silence.
class ReadingService : Service() {
  private val main = Handler(Looper.getMainLooper())
  private val audio by lazy { getSystemService(Context.AUDIO_SERVICE) as AudioManager }
  private val speech = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()
  private lateinit var session: MediaSession
  private lateinit var silence: AudioTrack
  private lateinit var awake: PowerManager.WakeLock
  private var sound: AudioFocusRequest? = null // held while reading
  private var interrupted = false // a call has the sound; it comes back
  private var listening = false // to headphones being pulled out

  private val rest = Runnable { stopSelf() }
  private val pulledOut = object : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = say("pause")
  }

  override fun onBind(intent: Intent?): IBinder? = null

  override fun onCreate() {
    super.onCreate()
    running = this
    (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
      .createNotificationChannel(NotificationChannel(CHANNEL, "Reading aloud", NotificationManager.IMPORTANCE_LOW))
    awake = (getSystemService(Context.POWER_SERVICE) as PowerManager).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "neuropal:reading")
    awake.setReferenceCounted(false)
    silence = silentTrack()
    session = MediaSession(this, "neuropal-reading")
    session.setCallback(object : MediaSession.Callback() {
      override fun onPlay() = say("play")
      override fun onPause() = say("pause")
      override fun onSkipToNext() = say("next")
      override fun onSkipToPrevious() = say("previous")
      override fun onStop() = say("stop")
    }, main)
    session.isActive = true
  }

  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
    update()
    intent?.action?.let { say(it) }
    return START_NOT_STICKY // without the app there is nobody to speak
  }

  override fun onTaskRemoved(rootIntent: Intent?) = stopSelf()

  override fun onDestroy() {
    running = null
    main.removeCallbacks(rest)
    quiet()
    release()
    silence.release()
    session.release()
    super.onDestroy()
  }

  private fun say(command: String) {
    tell?.invoke(command)
  }

  /** Show `now`: the notification, the media buttons, and what keeps the phone awake. */
  private fun update() {
    session.setMetadata(MediaMetadata.Builder().putString(MediaMetadata.METADATA_KEY_TITLE, now.title).putString(MediaMetadata.METADATA_KEY_ARTIST, now.chapter).build())
    session.setPlaybackState(
      PlaybackState.Builder()
        .setActions(PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_SKIP_TO_PREVIOUS or PlaybackState.ACTION_SKIP_TO_NEXT or PlaybackState.ACTION_STOP)
        .setState(if (now.playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED, PlaybackState.PLAYBACK_POSITION_UNKNOWN, 1f)
        .build()
    )
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) startForeground(NOTIFICATION, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
    else startForeground(NOTIFICATION, notification())
    main.removeCallbacks(rest)
    if (now.playing) hold()
    else {
      quiet()
      if (!interrupted) release()
      main.postDelayed(rest, REST_MS)
    }
  }

  private fun hold() {
    interrupted = false
    if (sound == null) {
      val ask = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN).setAudioAttributes(speech).setOnAudioFocusChangeListener({ focusChanged(it) }, main).build()
      if (audio.requestAudioFocus(ask) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
        say("pause") // in a call
        return
      }
      sound = ask
    }
    if (silence.state == AudioTrack.STATE_INITIALIZED) silence.play()
    awake.acquire(LONGEST_MS)
    if (!listening) registerReceiver(pulledOut, IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY))
    listening = true
  }

  private fun quiet() {
    if (silence.playState == AudioTrack.PLAYSTATE_PLAYING) silence.pause()
    if (awake.isHeld) awake.release()
    if (listening) unregisterReceiver(pulledOut)
    listening = false
  }

  private fun release() {
    sound?.let { audio.abandonAudioFocusRequest(it) }
    sound = null
    interrupted = false
  }

  private fun focusChanged(change: Int) {
    when (change) {
      AudioManager.AUDIOFOCUS_LOSS -> {
        release()
        say("pause")
      }
      AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
        interrupted = true
        say("interrupted")
      }
      AudioManager.AUDIOFOCUS_GAIN -> if (interrupted) say("over")
      // A short sound over the voice (a message): it reads on.
    }
  }

  private fun silentTrack(): AudioTrack {
    val second = ByteArray(RATE * 2)
    val track = AudioTrack.Builder()
      .setAudioAttributes(speech)
      .setAudioFormat(AudioFormat.Builder().setSampleRate(RATE).setEncoding(AudioFormat.ENCODING_PCM_16BIT).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
      .setTransferMode(AudioTrack.MODE_STATIC)
      .setBufferSizeInBytes(second.size)
      .build()
    track.write(second, 0, second.size)
    track.setLoopPoints(0, RATE, -1)
    return track
  }

  private fun notification(): Notification {
    val app = packageManager.getLaunchIntentForPackage(packageName)?.let { PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_IMMUTABLE) }
    val builder = Notification.Builder(this, CHANNEL)
      .setSmallIcon(R.drawable.np_reading)
      .setContentTitle(now.title)
      .setContentText(now.chapter)
      .setContentIntent(app)
      .setDeleteIntent(button("stop"))
      .setVisibility(Notification.VISIBILITY_PUBLIC)
      .setCategory(Notification.CATEGORY_TRANSPORT)
      .setOngoing(now.playing)
      .setOnlyAlertOnce(true)
      .setShowWhen(false)
      .addAction(action(android.R.drawable.ic_media_previous, "Back a sentence", "previous"))
      .addAction(if (now.playing) action(android.R.drawable.ic_media_pause, "Pause", "pause") else action(android.R.drawable.ic_media_play, "Read on", "play"))
      .addAction(action(android.R.drawable.ic_media_next, "Forward a sentence", "next"))
      .setStyle(Notification.MediaStyle().setMediaSession(session.sessionToken).setShowActionsInCompactView(0, 1, 2))
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
    return builder.build()
  }

  private fun button(command: String): PendingIntent =
    PendingIntent.getService(this, command.hashCode(), Intent(this, ReadingService::class.java).setAction(command), PendingIntent.FLAG_IMMUTABLE)

  private fun action(icon: Int, label: String, command: String): Notification.Action =
    Notification.Action.Builder(android.graphics.drawable.Icon.createWithResource(this, icon), label, button(command)).build()

  private data class Reading(val title: String = "", val chapter: String = "", val playing: Boolean = false)

  companion object {
    private const val CHANNEL = "np-reading"
    private const val NOTIFICATION = 7301
    private const val RATE = 8000
    /** Paused this long: the notification goes. The app still knows the place. */
    private const val REST_MS = 10 * 60 * 1000L
    /** Nobody listens longer than this at a stretch; if the app hangs, the phone sleeps again. */
    private const val LONGEST_MS = 6 * 60 * 60 * 1000L

    /** The app hears here what was pressed: "play", "pause", "next", "previous", "stop", "interrupted", "over". */
    @Volatile var tell: ((String) -> Unit)? = null
    @Volatile private var running: ReadingService? = null
    @Volatile private var now = Reading()

    fun show(context: Context, title: String, chapter: String, playing: Boolean) {
      if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
      now = Reading(title, chapter, playing)
      running?.let { service ->
        service.main.post { if (running === service) service.update() }
        return
      }
      if (!playing) return
      try {
        context.startForegroundService(Intent(context, ReadingService::class.java))
      } catch (e: IllegalStateException) {
        // Android 12 on: not from behind another app. The voice reads while NeuroPal is in front.
        Log.w("NpReader", "No reading service from the background", e)
      }
    }

    fun stop(context: Context) {
      context.stopService(Intent(context, ReadingService::class.java))
    }
  }
}
