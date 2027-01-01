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
  signingConfigs { debug { storeFile file('kb.p12'); storeType 'pkcs12'; storePassword 'kbkbkb'; keyAlias 'kb'; keyPassword 'kbkbkb' } }
  defaultConfig { applicationId 'ir.kb'; minSdk 26; targetSdk 34; versionCode 100 + ((System.getenv('GITHUB_RUN_NUMBER') ?: '1') as int); versionName '10.0' }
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
        val help = TextView(this)
        help.text = "کیبورد هوشمند میثم\n\nابتدا دکمه ۱ و سپس دکمه ۲ را بزنید. تنظیمات از دکمه سه‌نقطه روی خود کیبورد باز می‌شود."
        help.textSize = 16f
        help.setPadding(0, 0, 0, 32)
        box.addView(help)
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
        (getSystemService(CLIPBOARD_SERVICE) as ClipboardManager).removePrimaryClipChangedListener(clipListener)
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
        web?.postDelayed({ deliverVoice(); sendClip() }, 300)
    }

    private val clipListener = ClipboardManager.OnPrimaryClipChangedListener { sendClip() }

    private fun sendClip() {
        if (password) return
        val cm = getSystemService(CLIPBOARD_SERVICE) as ClipboardManager
        val x = cm.primaryClip?.getItemAt(0)?.coerceToText(this)?.toString() ?: return
        js("window.addClip && addClip(${JSONObject.quote(x)})")
    }

    override fun onCreate() {
        super.onCreate()
        (getSystemService(CLIPBOARD_SERVICE) as ClipboardManager).addPrimaryClipChangedListener(clipListener)
    }

    override fun onViewClicked(focusChanged: Boolean) {
        super.onViewClicked(focusChanged)
        js("window.tapField && tapField()")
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
                    val ok = tts?.setLanguage(Locale.forLanguageTag(lang)) ?: -2
                    if (ok < 0) Toast.makeText(this@KeyboardService, "موتور گفتار گوشی این زبان را ندارد", Toast.LENGTH_LONG).show()
                    else if (text.isBlank()) Toast.makeText(this@KeyboardService, "متنی برای خواندن نیست", Toast.LENGTH_SHORT).show()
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

        @Suppress("DEPRECATION")
        @JavascriptInterface
        fun vib(ms: Int) {
            val v = getSystemService(VIBRATOR_SERVICE) as android.os.Vibrator
            val use = android.media.AudioAttributes.Builder()
                .setUsage(android.media.AudioAttributes.USAGE_ASSISTANCE_ACCESSIBILITY).build()
            v.vibrate(android.os.VibrationEffect.createOneShot(ms.coerceIn(25, 200).toLong(), 255), use)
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
        fun sticker(data: String) {
            web?.post {
                try {
                    if (android.os.Build.VERSION.SDK_INT < 29) {
                        Toast.makeText(this@KeyboardService, "به اندروید ۱۰ یا بالاتر نیاز دارد", Toast.LENGTH_LONG).show()
                        return@post
                    }
                    val values = ContentValues()
                    values.put(MediaStore.Images.Media.DISPLAY_NAME, "sticker-" + System.currentTimeMillis() + ".png")
                    values.put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                    val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)!!
                    contentResolver.openOutputStream(uri)!!.use { it.write(Base64.decode(data.substringAfter(","), Base64.DEFAULT)) }
                    val info = android.view.inputmethod.InputContentInfo(uri, android.content.ClipDescription("sticker", arrayOf("image/png")))
                    val sent = currentInputConnection?.commitContent(info, android.view.inputmethod.InputConnection.INPUT_CONTENT_GRANT_READ_URI_PERMISSION, null) ?: false
                    if (!sent) Toast.makeText(this@KeyboardService, "این برنامه دریافت مستقیم ندارد؛ در گالری ذخیره شد", Toast.LENGTH_LONG).show()
                } catch (e: Exception) {
                    Toast.makeText(this@KeyboardService, "ارسال نشد", Toast.LENGTH_SHORT).show()
                }
            }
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
            val before = ic?.getTextBeforeCursor(100000, 0)?.toString() ?: ""
            val sel = ic?.getSelectedText(0)?.toString() ?: ""
            val after = ic?.getTextAfterCursor(100000, 0)?.toString() ?: ""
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

mkdir -p app/src/main/assets
for l in fa en; do curl -fsSL "https://raw.githubusercontent.com/hermitdave/FrequencyWords/master/content/2018/$l/${l}_50k.txt" -o app/src/main/assets/words_$l.txt || echo "word list $l not downloaded"; done
base64 -d > app/kb.p12 <<'EOF'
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
Z9czzuTPwMqXu2yNBAhUwo/BPnvThQICCAA=
EOF
