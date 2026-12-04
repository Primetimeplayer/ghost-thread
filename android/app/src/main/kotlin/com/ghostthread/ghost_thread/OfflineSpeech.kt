package com.ghostthread.ghost_thread

import android.content.Intent
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Passes the saved recording to the OS's on-device recognizer on Android 13+.
 * The generic recognizer can route audio off-device and is never constructed.
 */
internal class OfflineSpeech(private val activity: MainActivity) {
    private val handler = Handler(Looper.getMainLooper())
    private var running = false

    fun transcribe(path: String?, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33 || running || path == null ||
            !SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)) {
            result.success(null)
            return
        }
        val cache = activity.cacheDir.canonicalFile
        val recording = File(path).canonicalFile
        if (recording.parentFile != cache || !recording.name.startsWith("ghost_voice_") ||
            !recording.name.endsWith(".m4a") || recording.length() !in 1..5_000_000L) {
            result.success(null)
            return
        }

        running = true
        Thread {
            val pcm = runCatching { decode(recording) }.getOrNull()
            handler.post {
                if (pcm == null || activity.isDestroyed) {
                    pcm?.file?.delete()
                    running = false
                    result.success(null)
                } else {
                    recognize(pcm, result)
                }
            }
        }.start()
    }

    private data class Pcm(val file: File, val rate: Int, val channels: Int)

    private fun decode(recording: File): Pcm? {
        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        val raw = File.createTempFile("ghost_pcm_", ".raw", activity.cacheDir)
        var complete = false
        try {
            extractor.setDataSource(recording.path)
            val index = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
            } ?: return null
            val format = extractor.getTrackFormat(index)
            val rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            val channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            extractor.selectTrack(index)
            val codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            decoder = codec
            codec.configure(format, null, null, 0)
            codec.start()
            val info = MediaCodec.BufferInfo()
            val start = System.nanoTime()
            var inputEnded = false
            var outputEnded = false
            raw.outputStream().use { output ->
                while (!outputEnded && System.nanoTime() - start < 4_000_000_000L) {
                    if (!inputEnded) {
                        val input = codec.dequeueInputBuffer(5_000)
                        if (input >= 0) {
                            val buffer = codec.getInputBuffer(input)!!
                            buffer.clear()
                            val count = extractor.readSampleData(buffer, 0)
                            if (count < 0) {
                                codec.queueInputBuffer(input, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                inputEnded = true
                            } else {
                                codec.queueInputBuffer(input, 0, count, extractor.sampleTime, 0)
                                extractor.advance()
                            }
                        }
                    }
                    val indexOut = codec.dequeueOutputBuffer(info, 5_000)
                    if (indexOut >= 0) {
                        if (info.size > 0) {
                            val buffer = codec.getOutputBuffer(indexOut)!!
                            buffer.position(info.offset)
                            val bytes = ByteArray(info.size)
                            buffer.get(bytes)
                            output.write(bytes)
                        }
                        outputEnded = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                        codec.releaseOutputBuffer(indexOut, false)
                    }
                }
            }
            if (!outputEnded || raw.length() == 0L) return null
            complete = true
            return Pcm(raw, rate, channels)
        } finally {
            decoder?.release()
            extractor.release()
            if (!complete) raw.delete()
        }
    }

    private fun recognize(pcm: Pcm, result: MethodChannel.Result) {
        var recognizer: SpeechRecognizer? = null
        var descriptor: ParcelFileDescriptor? = null
        var finished = false
        fun finish(text: String?) {
            if (finished) return
            finished = true
            recognizer?.destroy()
            descriptor?.close()
            pcm.file.delete()
            running = false
            result.success(text)
        }
        try {
            val engine = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
            recognizer = engine
            descriptor = ParcelFileDescriptor.open(pcm.file, ParcelFileDescriptor.MODE_READ_ONLY)
            val request = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, descriptor)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, pcm.channels)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, pcm.rate)
            }
            engine.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) = Unit
                override fun onBeginningOfSpeech() = Unit
                override fun onRmsChanged(value: Float) = Unit
                override fun onBufferReceived(buffer: ByteArray?) = Unit
                override fun onEndOfSpeech() = Unit
                override fun onError(error: Int) = finish(null)
                override fun onResults(results: Bundle?) =
                    finish(results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull())
                override fun onPartialResults(partial: Bundle?) = Unit
                override fun onEvent(type: Int, params: Bundle?) = Unit
            })
            engine.startListening(request)
            handler.postDelayed({ finish(null) }, 12_000)
        } catch (_: Exception) {
            finish(null)
        }
    }
}
