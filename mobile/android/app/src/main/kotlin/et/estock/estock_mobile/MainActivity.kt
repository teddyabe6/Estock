package et.estock.estock_mobile

import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private var player: MediaPlayer? = null

    /** Whoever waits to hear what the owner answered to Android's own question. */
    private var asked: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "suqe/voice").setMethodCallHandler(::voice)
        MethodChannel(messenger, "suqe/bank_messages").setMethodCallHandler(::bankMessages)
        MethodChannel(messenger, "suqe/text_message").setMethodCallHandler(::textMessage)
    }

    /**
     * Open the phone's own messages with the words written in them, for the
     * person to read and send (lib/core/text_message.dart). It needs no
     * permission: this app sends nothing.
     */
    private fun textMessage(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "open") return result.notImplemented()
        // "smsto" is answered by apps that send SMS, and no others.
        val message = Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:" + call.argument<String>("phone").orEmpty()))
            .putExtra("sms_body", call.argument<String>("text"))
        try {
            startActivity(message)
            result.success(true)
        } catch (nothingSends: ActivityNotFoundException) {
            result.success(false)
        }
    }

    /** Say what the app has joined into one sound (lib/core/voice.dart). */
    private fun voice(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "say") return result.notImplemented()
        val sound = File(cacheDir, "said.wav")
        try {
            sound.writeBytes(call.arguments as ByteArray)
            player?.release()
            player = MediaPlayer().apply {
                setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build(),
                )
                setDataSource(sound.path)
                prepare()
                start()
            }
            result.success(null)
        } catch (problem: IOException) {
            result.error("no_sound", problem.message, null)
        }
    }

    /** The owner's app alone has this part (lib/core/bank_messages.dart). */
    private fun bankMessages(call: MethodCall, result: MethodChannel.Result) {
        when {
            !OwnersPart.IS_HERE -> result.notImplemented()
            call.method == "ask" -> ask(result)
            else -> worker.execute {
                val answer = runCatching { OwnersPart.call(applicationContext, call.method, call.arguments as String) }
                runOnUiThread { answer.fold(result::success) { result.error("failed", it.toString(), null) } }
            }
        }
    }

    private fun ask(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return result.success("yes")
        asked?.success("no")
        asked = result
        requestPermissions(OwnersPart.permissions, ASKED)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        if (requestCode != ASKED) return super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        val isYes = grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }
        asked?.success(
            when {
                isYes -> "yes"
                permissions.any(::shouldShowRequestPermissionRationale) -> "no"
                // Android will not show its question again, or never would: only its settings are left.
                else -> "settings"
            },
        )
        asked = null
    }

    override fun onDestroy() {
        player?.release()
        worker.shutdown()
        super.onDestroy()
    }

    private companion object {
        const val ASKED = 71_203
    }
}
