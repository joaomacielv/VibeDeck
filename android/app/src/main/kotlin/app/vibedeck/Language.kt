package app.vibedeck

import android.content.Context
import android.content.SharedPreferences
import android.content.res.AssetManager
import android.content.res.Resources
import android.text.TextUtils
import android.view.View
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.util.Locale
import org.json.JSONObject

/** Interface language: US English by default, or the system language when the person chooses it. Translations come from i18n/<code>.json, the same files the Mac uses. */
object Language {
    private var prefs: SharedPreferences? = null
    private var assets: AssetManager? = null
    private var available = emptySet<String>()
    /** "en", "system" or null until the first choice. */
    var choice by mutableStateOf<String?>(null); private set
    var asking by mutableStateOf(false)
    var table by mutableStateOf(emptyMap<String, String>()); private set
    var rtl by mutableStateOf(false); private set
    private val system get() = Resources.getSystem().configuration.locales[0]

    /** Translation that serves the system language: pt-PT → "pt", zh-HK → "zh-Hant". English when there is none. */
    fun match(l: Locale, available: Set<String>): String {
        val script = l.script.ifEmpty { if (l.language != "zh") "" else if (l.country in setOf("TW", "HK", "MO")) "Hant" else "Hans" }
        return listOf("${l.language}-$script", l.language).firstOrNull { it in available } ?: "en"
    }

    fun load(c: Context) {
        assets = c.assets
        available = c.assets.list("").orEmpty().filter { it.endsWith(".json") }.map { it.removeSuffix(".json") }.toSet()
        prefs = c.getSharedPreferences("language", Context.MODE_PRIVATE)
        choice = prefs?.getString("language", null)
        asking = choice == null
        apply()
    }

    fun choose(c: String) {
        choice = c
        prefs?.edit()?.putString("language", c)?.apply()
        apply()
        asking = false
    }

    private fun apply() {
        val code = if (choice == "system") match(system, available) else "en"
        table = if (code == "en") emptyMap() else JSONObject(assets!!.open("$code.json").bufferedReader().use { it.readText() }).let { o -> o.keys().asSequence().associateWith(o::getString) }
        rtl = TextUtils.getLayoutDirectionFromLocale(Locale.forLanguageTag(code)) == View.LAYOUT_DIRECTION_RTL
    }

    /** The name of the system language, written in itself. */
    val systemHint: String get() {
        val name = system.getDisplayName(system).replaceFirstChar { it.titlecase(system) }
        return if (system.language == "en" || match(system, available) != "en") name else "$name isn’t translated yet, so English will be used"
    }
}

/** English is the key; without a translation, the English itself is shown. {0}, {1}… take the values. */
fun L(en: String, vararg args: Any?): String = fill(Language.table[en] ?: en, args)

fun fill(s: String, args: Array<out Any?>) = Regex("\\{(\\d)\\}").replace(s) { m -> m.groupValues[1].toInt().let { if (it in args.indices) args[it].toString() else m.value } }

/** First launch, with English already selected; also opens from the options. */
@Composable
fun ChooseLanguage() {
    var pick by rememberSaveable { mutableStateOf(Language.choice ?: "en") }
    Text("Choose your language", color = Paper, fontSize = 26.sp, fontWeight = FontWeight.SemiBold)
    Option("English (US)", null, pick == "en") { pick = "en" }
    Option("Use my system language", Language.systemHint, pick == "system") { pick = "system" }
    Button({ Language.choose(pick) }) { Text("Continue") }
}

@Composable
private fun Option(title: String, detail: String?, on: Boolean, pick: () -> Unit) {
    Surface(Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).clickable(role = Role.RadioButton, onClick = pick), color = Color(if (on) 0x33FFFFFF else 0x14FFFFFF)) {
        Row(Modifier.padding(16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            RadioButton(on, null)
            Column {
                Text(title, color = Paper, fontSize = 18.sp, fontWeight = FontWeight.Medium)
                if (detail != null) Text(detail, color = Quiet, fontSize = 14.sp)
            }
        }
    }
}
