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
  defaultConfig { applicationId 'ir.kb'; minSdk 26; targetSdk 34; versionCode 4; versionName '4.0' }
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
  <application android:label="کیبورد من" android:allowBackup="false">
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
            web?.post {
                recognizer?.destroy()
                val r = SpeechRecognizer.createSpeechRecognizer(this@KeyboardService)
                recognizer = r
                r.setRecognitionListener(object : RecognitionListener {
                    override fun onResults(results: Bundle?) {
                        val x = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull() ?: return
                        js("voiceResult(${JSONObject.quote(x)})")
                    }
                    override fun onError(error: Int) { js("voiceError()") }
                    override fun onReadyForSpeech(p: Bundle?) { Toast.makeText(this@KeyboardService, "صحبت کنید", Toast.LENGTH_SHORT).show() }
                    override fun onBeginningOfSpeech() {}
                    override fun onRmsChanged(v: Float) {}
                    override fun onBufferReceived(b: ByteArray?) {}
                    override fun onEndOfSpeech() {}
                    override fun onPartialResults(b: Bundle?) {}
                    override fun onEvent(t: Int, b: Bundle?) {}
                })
                r.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE, lang))
            }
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
