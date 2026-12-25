package com.tokyonasu.viewerduo.core

/** Every word the app says, in Japanese and in English, side by side where it is used. */
object L10n {
    /** Set once when the app starts, from the language of the device. */
    @Volatile
    var isJa: Boolean = java.util.Locale.getDefault().language == "ja"

    fun t(ja: String, en: String): String = if (isJa) ja else en
}
