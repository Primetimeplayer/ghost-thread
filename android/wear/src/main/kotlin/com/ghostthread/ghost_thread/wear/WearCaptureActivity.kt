package com.ghostthread.ghost_thread.wear

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.view.Gravity
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.google.android.gms.wearable.Wearable
import java.util.UUID
import org.json.JSONObject

class WearCaptureActivity : Activity() {
    private lateinit var text: EditText
    private lateinit var status: TextView
    private var recognizer: SpeechRecognizer? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(22, 18, 22, 22)
        }
        text = EditText(this).apply { hint = "Thought" }
        status = TextView(this)
        val send = Button(this).apply { this.text = "Send thought"; setOnClickListener { send() } }
        val record = Button(this).apply { this.text = "Dictate offline"; setOnClickListener { dictate() } }
        column.addView(text)
        column.addView(record)
        column.addView(send)
        column.addView(status)
        setContentView(ScrollView(this).apply { addView(column) })
    }

    private fun send() {
        val content = text.text.toString().trim()
        if (content.isEmpty() || content.length > 4000) return
        val data = JSONObject().put("id", UUID.randomUUID().toString()).put("text", content)
            .toString().toByteArray(Charsets.UTF_8)
        Wearable.getNodeClient(this).connectedNodes.addOnSuccessListener { nodes ->
            val nearby = nodes.firstOrNull { it.isNearby }
            if (nearby == null) {
                status.text = "Bring your paired phone nearby."
            } else {
                Wearable.getMessageClient(this).sendMessage(nearby.id, "/ghostthread/capture/v2", data)
                    .addOnSuccessListener { text.text.clear(); status.text = "Sent to phone" }
                    .addOnFailureListener { status.text = "Could not deliver the thought." }
            }
        }.addOnFailureListener { status.text = "Paired phone unavailable." }
    }

    private fun dictate() {
        if (Build.VERSION.SDK_INT < 31 || !SpeechRecognizer.isOnDeviceRecognitionAvailable(this)) {
            status.text = "Transcript unavailable offline"
            return
        }
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 2)
            return
        }
        recognizer?.destroy()
        val recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(this)
        this.recognizer = recognizer
        recognizer.setRecognitionListener(object : RecognitionListener {
            override fun onReadyForSpeech(params: Bundle?) { status.text = "Listening" }
            override fun onBeginningOfSpeech() = Unit
            override fun onRmsChanged(value: Float) = Unit
            override fun onBufferReceived(buffer: ByteArray?) = Unit
            override fun onEndOfSpeech() = Unit
            override fun onError(error: Int) { status.text = "Transcript unavailable offline" }
            override fun onResults(result: Bundle?) {
                val words = result?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
                if (words != null) text.setText(words)
                status.text = if (words == null) "Transcript unavailable offline" else ""
            }
            override fun onPartialResults(partial: Bundle?) = Unit
            override fun onEvent(event: Int, params: Bundle?) = Unit
        })
        recognizer.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        })
    }

    override fun onDestroy() {
        recognizer?.destroy()
        super.onDestroy()
    }
}
