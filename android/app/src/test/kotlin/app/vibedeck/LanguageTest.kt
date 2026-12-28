package app.vibedeck

import java.io.File
import java.util.Locale
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LanguageTest {
    private val files = File("../../i18n").listFiles { f -> f.extension == "json" }!!
    private val codes = files.map { it.nameWithoutExtension }.toSet()

    @Test fun everyTextHasATranslation() {
        val keys = File("src/main/kotlin").walk().filter { it.extension == "kt" }
            .flatMap { f -> Regex("\\bL\\(\"((?:[^\"\\\\]|\\\\.)*)\"").findAll(f.readText()).map { it.groupValues[1] } }.toSet()
        assertTrue(keys.size > 30)
        assertTrue(files.size >= 12)
        fun holes(s: String) = Regex("\\{\\d\\}").findAll(s).map { it.value }.sorted().toList()
        for (f in files) {
            val t = JSONObject(f.readText())
            assertEquals(f.name, emptyList<String>(), keys.filter { t.optString(it).isBlank() }.sorted())
            t.keys().forEach { assertEquals(f.name, holes(it), holes(t.getString(it))) }
        }
    }

    @Test fun systemLanguageFindsItsTranslation() {
        mapOf("en-US" to "en", "pt-BR" to "pt", "pt-PT" to "pt", "es-MX" to "es", "fr-CA" to "fr", "de-AT" to "de", "ar-EG" to "ar", "hi-IN" to "hi",
            "zh-CN" to "zh-Hans", "zh-Hans-SG" to "zh-Hans", "zh-TW" to "zh-Hant", "zh-Hant-HK" to "zh-Hant", "sw-KE" to "en")
            .forEach { (tag, code) -> assertEquals(tag, code, Language.match(Locale.forLanguageTag(tag), codes)) }
        assertEquals("Now approve on Mac.", fill("Now approve on {0}.", arrayOf("Mac")))
    }
}
