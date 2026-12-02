package com.athleteiq.athlete_iq

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread
import kotlin.math.PI
import kotlin.math.sin

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.athleteiq/audio"
    private var currentTrack: AudioTrack? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "playTone" -> {
                    val frequency = (call.argument<Double>("frequency") ?: 440.0)
                    val durationMs = (call.argument<Int>("durationMs") ?: 150)
                    playTone(frequency, durationMs)
                    result.success(true)
                }
                "stopTone" -> {
                    stopCurrentTone()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    @Synchronized
    private fun stopCurrentTone() {
        try {
            currentTrack?.let {
                if (it.playState == AudioTrack.PLAYSTATE_PLAYING) {
                    it.stop()
                }
                it.release()
            }
        } catch (_: Exception) {}
        currentTrack = null
    }

    private fun playTone(frequency: Double, durationMs: Int) {
        thread(start = true, name = "AudioToneThread") {
            try {
                stopCurrentTone()
                val sampleRate = 22050
                val numSamples = (durationMs * sampleRate) / 1000
                if (numSamples <= 0) return@thread

                val buffer = ShortArray(numSamples)
                val rampSamples = (0.005 * sampleRate).toInt().coerceAtLeast(1)

                for (i in 0 until numSamples) {
                    var factor = 1.0
                    if (i < rampSamples) {
                        factor = i.toDouble() / rampSamples
                    } else if (i > numSamples - rampSamples) {
                        factor = (numSamples - i).toDouble() / rampSamples
                    }
                    val sample = sin(2.0 * PI * i * frequency / sampleRate) * 0.75 * Short.MAX_VALUE * factor
                    buffer[i] = sample.toInt().toShort()
                }

                val audioAttributes = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()

                val audioFormat = AudioFormat.Builder()
                    .setSampleRate(sampleRate)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build()

                val track = AudioTrack.Builder()
                    .setAudioAttributes(audioAttributes)
                    .setAudioFormat(audioFormat)
                    .setBufferSizeInBytes(buffer.size * 2)
                    .setTransferMode(AudioTrack.MODE_STATIC)
                    .build()

                track.write(buffer, 0, buffer.size)
                track.play()

                synchronized(this) {
                    currentTrack = track
                }
            } catch (_: Exception) {
                // Graceful fallback
            }
        }
    }

    override fun onDestroy() {
        stopCurrentTone()
        super.onDestroy()
    }
}
