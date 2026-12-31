set -e
mkdir -p .
cat > settings.gradle <<'EOF'
pluginManagement { repositories { google(); mavenCentral(); gradlePluginPortal() } }
dependencyResolutionManagement { repositories { google(); mavenCentral() } }
include ':app'
EOF
mkdir -p .
cat > build.gradle <<'EOF'
plugins {
  id 'com.android.application' version '8.5.2' apply false
  id 'org.jetbrains.kotlin.android' version '1.9.24' apply false
}
EOF
mkdir -p app
printf 'android.useAndroidX=true\n' > gradle.properties
cat > app/build.gradle <<'EOF'
plugins { id 'com.android.application'; id 'org.jetbrains.kotlin.android' }
android {
  namespace 'ir.kb'
  compileSdk 34
  defaultConfig { applicationId 'ir.kb'; minSdk 26; targetSdk 34; versionCode 6; versionName '6.0' }
  compileOptions { sourceCompatibility JavaVersion.VERSION_17; targetCompatibility JavaVersion.VERSION_17 }
  kotlinOptions { jvmTarget = '17' }
}
dependencies { implementation 'com.google.mlkit:translate:17.0.3' }
EOF
mkdir -p app/src/main
cat > app/src/main/AndroidManifest.xml <<'EOF'
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
  <uses-permission android:name="android.permission.INTERNET"/>
  <uses-permission android:name="android.permission.VIBRATE"/>
  <uses-permission android:name="android.permission.RECORD_AUDIO"/>
  <queries>
    <intent><action android:name="android.speech.RecognitionService"/></intent>
    <intent><action android:name="android.intent.action.TTS_SERVICE"/></intent>
  </queries>
  <application android:label="کیبورد هوشمند میثم" android:icon="@mipmap/ic_launcher" android:roundIcon="@mipmap/ic_launcher" android:allowBackup="false">
    <activity android:name=".MainActivity" android:exported="true">
      <intent-filter>
        <action android:name="android.intent.action.MAIN"/>
        <category android:name="android.intent.category.LAUNCHER"/>
      </intent-filter>
    </activity>
    <service android:name=".KeyboardService" android:exported="true" android:permission="android.permission.BIND_INPUT_METHOD">
      <intent-filter><action android:name="android.view.InputMethod"/></intent-filter>
      <meta-data android:name="android.view.im" android:resource="@xml/method"/>
    </service>
    <activity android:name=".VoiceActivity" android:exported="false" android:excludeFromRecents="true" android:theme="@android:style/Theme.Translucent.NoTitleBar"/>
    <activity android:name=".PickActivity" android:exported="false" android:theme="@android:style/Theme.Translucent.NoTitleBar"/>
  </application>
</manifest>
EOF
mkdir -p app/src/main/res/xml
cat > app/src/main/res/xml/method.xml <<'EOF'
<input-method xmlns:android="http://schemas.android.com/apk/res/android"/>
EOF
mkdir -p app/src/main/java/ir/kb
cat > app/src/main/java/ir/kb/MainActivity.kt <<'EOF'
package ir.kb

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.provider.Settings
import android.view.inputmethod.InputMethodManager
import android.widget.*

class MainActivity : Activity() {
    override fun onCreate(s: Bundle?) {
        super.onCreate(s)
        val box = LinearLayout(this)
        box.orientation = LinearLayout.VERTICAL
        box.setPadding(48, 48, 48, 48)
        val one = Button(this)
        one.text = "۱. فعال‌سازی کیبورد"
        one.setOnClickListener { startActivity(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS)) }
        val two = Button(this)
        two.text = "۲. انتخاب کیبورد"
        two.setOnClickListener { (getSystemService(INPUT_METHOD_SERVICE) as InputMethodManager).showInputMethodPicker() }
        val test = EditText(this)
        test.hint = "اینجا امتحان کنید"
        box.addView(one)
        box.addView(two)
        box.addView(test)
        setContentView(box)
        requestPermissions(arrayOf(android.Manifest.permission.RECORD_AUDIO), 1)
    }
}
EOF
mkdir -p app/src/main/java/ir/kb
cat > app/src/main/java/ir/kb/KeyboardService.kt <<'EOF'
package ir.kb

import android.annotation.SuppressLint
import android.content.ClipData
import android.content.ClipboardManager
import android.inputmethodservice.InputMethodService
import android.text.InputType
import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.ExtractedTextRequest
import android.webkit.JavascriptInterface
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import org.json.JSONObject
import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.MediaStore
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.util.Base64
import android.webkit.JsResult
import android.webkit.ValueCallback
import android.webkit.WebChromeClient
import android.widget.Toast
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.TranslatorOptions
import java.util.Locale

class KeyboardService : InputMethodService() {
    private var web: WebView? = null
    private var ready = false
    private var password = false

    @SuppressLint("SetJavaScriptEnabled")
    override fun onCreateInputView(): View {
        ready = false
        val w = WebView(this)
        w.settings.javaScriptEnabled = true
        w.settings.domStorageEnabled = true
        w.settings.mediaPlaybackRequiresUserGesture = false
        @Suppress("DEPRECATION")
        w.settings.allowUniversalAccessFromFileURLs = true
        w.addJavascriptInterface(Bridge(), "A")
        w.webViewClient = object : WebViewClient() {
            override fun onPageFinished(view: WebView?, url: String?) {
                ready = true
                begin()
            }
        }
        w.webChromeClient = object : WebChromeClient() {
            override fun onJsAlert(view: WebView?, url: String?, message: String?, result: JsResult?): Boolean {
                Toast.makeText(this@KeyboardService, message, Toast.LENGTH_LONG).show()
                result?.confirm()
                return true
            }
            override fun onShowFileChooser(view: WebView?, callback: ValueCallback<Array<Uri>>?, params: FileChooserParams?): Boolean {
                PickActivity.callback?.onReceiveValue(null)
                PickActivity.callback = callback
                PickActivity.type = params?.acceptTypes?.firstOrNull()?.takeIf { it.startsWith("image") } ?: "*/*"
                startActivity(Intent(this@KeyboardService, PickActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return true
            }
        }
        w.loadUrl("file:///android_asset/keyboard.html")
        web = w
        val box = FrameLayout(this)
        val h = (resources.displayMetrics.heightPixels * 0.48).toInt()
        box.addView(w, FrameLayout.LayoutParams(-1, h))
        return box
    }

    private var tts: TextToSpeech? = null
    private var recognizer: SpeechRecognizer? = null

    private fun js(code: String) { web?.post { web?.evaluateJavascript(code, null) } }

    override fun onDestroy() {
        tts?.shutdown()
        recognizer?.destroy()
        super.onDestroy()
    }

    @Volatile private var canBack = false

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (keyCode == KeyEvent.KEYCODE_BACK && isInputViewShown && canBack) {
            js("window.goBack && goBack()")
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    private fun deliverVoice() {
        val x = VoiceActivity.pending ?: return
        if (currentInputConnection?.commitText(x, 1) == true) VoiceActivity.pending = null
    }

    override fun onWindowShown() {
        super.onWindowShown()
        web?.postDelayed({ deliverVoice() }, 300)
    }

    override fun onEvaluateFullscreenMode() = false

    private fun begin() {
        if (ready) web?.evaluateJavascript("window.start && start($password)", null)
    }

    override fun onStartInputView(info: EditorInfo?, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        val t = info?.inputType ?: 0
        val v = t and InputType.TYPE_MASK_VARIATION
        password = v == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
            v == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD ||
            v == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD ||
            (t and InputType.TYPE_MASK_CLASS == InputType.TYPE_CLASS_NUMBER && v == InputType.TYPE_NUMBER_VARIATION_PASSWORD)
        begin()
    }

    override fun onUpdateSelection(a: Int, b: Int, c: Int, d: Int, e: Int, f: Int) {
        super.onUpdateSelection(a, b, c, d, e, f)
        if (ready) web?.evaluateJavascript("window.pull && pull()", null)
    }

    inner class Bridge {
        @JavascriptInterface
        fun say(text: String, lang: String) {
            web?.post {
                val speak = {
                    tts?.language = Locale.forLanguageTag(lang)
                    tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "kb")
                }
                if (tts == null) tts = TextToSpeech(this@KeyboardService) { if (it == TextToSpeech.SUCCESS) speak() }
                else speak()
                Unit
            }
        }

        @JavascriptInterface
        fun voice(lang: String) {
            VoiceActivity.lang = lang
            try {
                startActivity(Intent(this@KeyboardService, VoiceActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            } catch (e: Exception) { js("voiceError()") }
        }

        @JavascriptInterface
        fun vib(ms: Int) {
            val v = getSystemService(VIBRATOR_SERVICE) as android.os.Vibrator
            v.vibrate(android.os.VibrationEffect.createOneShot(ms.coerceIn(1, 200).toLong(), android.os.VibrationEffect.DEFAULT_AMPLITUDE))
        }

        @JavascriptInterface
        fun silent(): Boolean =
            (getSystemService(AUDIO_SERVICE) as android.media.AudioManager).ringerMode != android.media.AudioManager.RINGER_MODE_NORMAL

        @JavascriptInterface
        fun height(f: Double) {
            web?.post {
                val w = web ?: return@post
                val p = w.layoutParams ?: return@post
                p.height = (resources.displayMetrics.heightPixels * f).toInt()
                w.layoutParams = p
            }
        }

        @JavascriptInterface
        fun saveText(name: String, data: String): Boolean {
            if (android.os.Build.VERSION.SDK_INT < 29) return false
            return try {
                val values = ContentValues()
                values.put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                values.put(MediaStore.MediaColumns.MIME_TYPE, "application/json")
                val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)!!
                contentResolver.openOutputStream(uri)!!.use { it.write(data.toByteArray()) }
                true
            } catch (e: Exception) { false }
        }

        @JavascriptInterface
        fun translate(from: String, to: String, text: String, id: Int) {
            val s = TranslateLanguage.fromLanguageTag(from)
            val d = TranslateLanguage.fromLanguageTag(to)
            if (s == null || d == null) { js("trDone($id, null)"); return }
            val client = Translation.getClient(TranslatorOptions.Builder().setSourceLanguage(s).setTargetLanguage(d).build())
            client.downloadModelIfNeeded()
                .addOnSuccessListener {
                    client.translate(text)
                        .addOnSuccessListener { js("trDone($id, ${JSONObject.quote(it)})"); client.close() }
                        .addOnFailureListener { js("trDone($id, null)"); client.close() }
                }
                .addOnFailureListener { js("trDone($id, null)"); client.close() }
        }

        @JavascriptInterface
        fun save(data: String, name: String) {
            var message = "ذخیره نشد"
            try {
                if (android.os.Build.VERSION.SDK_INT >= 29) {
                    val values = ContentValues()
                    values.put(MediaStore.Images.Media.DISPLAY_NAME, name)
                    values.put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                    val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                    if (uri != null) {
                        contentResolver.openOutputStream(uri)?.use { it.write(Base64.decode(data.substringAfter(","), Base64.DEFAULT)) }
                        message = "در گالری ذخیره شد"
                    }
                } else message = "ذخیره در گالری به اندروید ۱۰ یا بالاتر نیاز دارد"
            } catch (e: Exception) {
                message = "ذخیره نشد"
            }
            web?.post { Toast.makeText(this@KeyboardService, message, Toast.LENGTH_SHORT).show() }
        }

        @JavascriptInterface
        fun canBack(value: Boolean) { this@KeyboardService.canBack = value }

        @JavascriptInterface
        fun state(): String {
            val ic = currentInputConnection
            val before = ic?.getTextBeforeCursor(2000, 0)?.toString() ?: ""
            val sel = ic?.getSelectedText(0)?.toString() ?: ""
            val after = ic?.getTextAfterCursor(1000, 0)?.toString() ?: ""
            return JSONObject().put("v", before + sel + after)
                .put("a", before.length).put("b", before.length + sel.length).toString()
        }

        @JavascriptInterface
        fun apply(cursor: Int, from: Int, to: Int, text: String, a: Int, b: Int) {
            val ic = currentInputConnection ?: return
            val info = currentInputEditorInfo
            val options = info?.imeOptions ?: 0
            val action = options and EditorInfo.IME_MASK_ACTION
            if (text == "\n" && from == to) {
                if (options and EditorInfo.IME_FLAG_NO_ENTER_ACTION == 0 &&
                    action != EditorInfo.IME_ACTION_NONE && action != EditorInfo.IME_ACTION_UNSPECIFIED)
                    ic.performEditorAction(action)
                else sendDownUpKeyEvents(KeyEvent.KEYCODE_ENTER)
                return
            }
            val ex = ic.getExtractedText(ExtractedTextRequest(), 0)
            if (ex == null) {
                ic.deleteSurroundingText(maxOf(0, cursor - from), maxOf(0, to - cursor))
                ic.commitText(text, 1)
                return
            }
            val start = ex.startOffset + minOf(ex.selectionStart, ex.selectionEnd) - cursor
            ic.beginBatchEdit()
            if (from != to || text.isNotEmpty()) {
                ic.setSelection(start + from, start + to)
                ic.commitText(text, 1)
            }
            ic.setSelection(start + a, start + b)
            ic.endBatchEdit()
        }

        @JavascriptInterface
        fun clip(): String {
            val cm = getSystemService(CLIPBOARD_SERVICE) as ClipboardManager
            return cm.primaryClip?.getItemAt(0)?.coerceToText(this@KeyboardService)?.toString() ?: ""
        }

        @JavascriptInterface
        fun setClip(s: String) {
            val cm = getSystemService(CLIPBOARD_SERVICE) as ClipboardManager
            cm.setPrimaryClip(ClipData.newPlainText("kb", s))
        }
    }
}
EOF
cat > app/src/main/java/ir/kb/PickActivity.kt <<'EOF'
package ir.kb

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.webkit.ValueCallback

class PickActivity : Activity() {
    companion object {
        var callback: ValueCallback<Array<Uri>>? = null
        var type = "*/*"
    }

    override fun onCreate(s: Bundle?) {
        super.onCreate(s)
        if (s == null) startActivityForResult(Intent(Intent.ACTION_GET_CONTENT).addCategory(Intent.CATEGORY_OPENABLE).setType(type), 1)
    }

    override fun onActivityResult(request: Int, result: Int, data: Intent?) {
        super.onActivityResult(request, result, data)
        val uri = data?.data
        callback?.onReceiveValue(if (result == RESULT_OK && uri != null) arrayOf(uri) else null)
        callback = null
        finish()
    }
}
EOF
mkdir -p app/src/main/assets
cp keyboard.html app/src/main/assets/

mkdir -p app/src/main/res/drawable app/src/main/res/mipmap-anydpi-v26
cat > app/src/main/res/drawable/ic_bg.xml <<'EOF'
<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">
  <path android:fillColor="#4F46E5" android:pathData="M0,0h108v108h-108z"/>
  <path android:fillColor="#9333EA" android:pathData="M108,0v108h-108z"/>
</vector>
EOF
cat > app/src/main/res/drawable/ic_fg.xml <<'EOF'
<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">
  <path android:fillColor="#FFFFFF" android:pathData="M32,42h44a7,7 0 0 1 7,7v24a7,7 0 0 1 -7,7h-44a7,7 0 0 1 -7,-7v-24a7,7 0 0 1 7,-7z"/>
  <path android:fillColor="#4338CA" android:pathData="M33,48h3a2,2 0 0 1 2,2v2a2,2 0 0 1 -2,2h-3a2,2 0 0 1 -2,-2v-2a2,2 0 0 1 2,-2z"/>
  <path android:fillColor="#4338CA" android:pathData="M43,48h3a2,2 0 0 1 2,2v2a2,2 0 0 1 -2,2h-3a2,2 0 0 1 -2,-2v-2a2,2 0 0 1 2,-2z"/>
  <path android:fillColor="#4338CA" android:pathData="M53,48h3a2,2 0 0 1 2,2v2a2,2 0 0 1 -2,2h-3a2,2 0 0 1 -2,-2v-2a2,2 0 0 1 2,-2z"/>
  <path android:fillColor="#4338CA" android:pathData="M63,48h3a2,2 0 0 1 2,2v2a2,2 0 0 1 -2,2h-3a2,2 0 0 1 -2,-2v-2a2,2 0 0 1 2,-2z"/>
  <path android:fillColor="#4338CA" android:pathData="M73,48h3a2,2 0 0 1 2,2v2a2,2 0 0 1 -2,2h-3a2,2 0 0 1 -2,-2v-2a2,2 0 0 1 2,-2z"/>
  <path android:fillColor="#4338CA" android:pathData="M33,57h3a2,2 0 0 1 2,2v2a2,2 0 0 1 -2,2h-3a2,2 0 0 1 -2,-2v-2a2,2 0 0 1 2,-2z"/>
  <path android:fillColor="#4338CA" android:pathData="M43,57h3a2,2 0 0 1 2,2v2a2,2 0 0 1 -2,2h-3a2,2 0 0 1 -2,-2v-2a2,2 0 0 1 2,-2z"/>
  <path android:fillColor="#4338CA" android:pathData="M53,57h3a2,2 0 0 1 2,2v2a2,2 0 0 1 -2,2h-3a2,2 0 0 1 -2,-2v-2a2,2 0 0 1 2,-2z"/>
  <path android:fillColor="#4338CA" android:pathData="M63,57h3a2,2 0 0 1 2,2v2a2,2 0 0 1 -2,2h-3a2,2 0 0 1 -2,-2v-2a2,2 0 0 1 2,-2z"/>
  <path android:fillColor="#4338CA" android:pathData="M73,57h3a2,2 0 0 1 2,2v2a2,2 0 0 1 -2,2h-3a2,2 0 0 1 -2,-2v-2a2,2 0 0 1 2,-2z"/>
  <path android:fillColor="#4338CA" android:pathData="M33,66h3a2,2 0 0 1 2,2v2a2,2 0 0 1 -2,2h-3a2,2 0 0 1 -2,-2v-2a2,2 0 0 1 2,-2z"/>
  <path android:fillColor="#F59E0B" android:pathData="M43,66h23a2,2 0 0 1 2,2v2a2,2 0 0 1 -2,2h-23a2,2 0 0 1 -2,-2v-2a2,2 0 0 1 2,-2z"/>
  <path android:fillColor="#4338CA" android:pathData="M73,66h3a2,2 0 0 1 2,2v2a2,2 0 0 1 -2,2h-3a2,2 0 0 1 -2,-2v-2a2,2 0 0 1 2,-2z"/>
  <path android:fillColor="#FDE68A" android:pathData="M70,20 L73,29 L82,32 L73,35 L70,44 L67,35 L58,32 L67,29z"/>
  <path android:fillColor="#FFFFFF" android:pathData="M53,28 L54.5,32.5 L59,34 L54.5,35.5 L53,40 L51.5,35.5 L47,34 L51.5,32.5z"/>
</vector>
EOF
cat > app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml <<'EOF'
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
  <background android:drawable="@drawable/ic_bg"/>
  <foreground android:drawable="@drawable/ic_fg"/>
</adaptive-icon>
EOF
cat > app/src/main/java/ir/kb/VoiceActivity.kt <<'EOF'
package ir.kb

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.speech.RecognizerIntent
import android.widget.Toast

class VoiceActivity : Activity() {
    companion object {
        var lang = "fa-IR"
        var pending: String? = null
    }

    override fun onCreate(s: Bundle?) {
        super.onCreate(s)
        if (s != null) return
        try {
            startActivityForResult(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE, lang), 1)
        } catch (e: Exception) {
            Toast.makeText(this, "برای تایپ صوتی برنامه Google لازم است", Toast.LENGTH_LONG).show()
            finish()
        }
    }

    override fun onActivityResult(request: Int, result: Int, data: Intent?) {
        super.onActivityResult(request, result, data)
        pending = data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
        finish()
    }
}
EOF
