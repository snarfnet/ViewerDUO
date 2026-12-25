package com.tokyonasu.viewerduo.core

/** A colour, each part from 0 to 1. */
data class Rgb(val r: Double, val g: Double, val b: Double) {
    /** 0xAARRGGBB, as Android wants it. */
    fun argb(alpha: Double = 1.0): Int {
        fun c(v: Double) = (v.coerceIn(0.0, 1.0) * 255 + 0.5).toInt()
        return (c(alpha) shl 24) or (c(r) shl 16) or (c(g) shl 8) or c(b)
    }
}

/** The paper a text is printed on. The colours are the iPhone app's. */
enum class Paper(val id: String, val background: Rgb, val text: Rgb, val heading: Rgb, val muted: Rgb, val vignette: Double, val isDark: Boolean = false) {
    WHITE("white", Rgb(0.99, 0.99, 0.985), Rgb(0.12, 0.12, 0.13), Rgb(0.08, 0.08, 0.09), Rgb(0.55, 0.55, 0.56), 0.0),
    CREAM("cream", Rgb(0.98, 0.955, 0.90), Rgb(0.17, 0.14, 0.11), Rgb(0.12, 0.09, 0.06), Rgb(0.58, 0.53, 0.46), 0.04),
    PARCHMENT("parchment", Rgb(0.92, 0.86, 0.72), Rgb(0.22, 0.15, 0.09), Rgb(0.30, 0.16, 0.08), Rgb(0.55, 0.45, 0.33), 0.16),
    SEPIA("sepia", Rgb(0.95, 0.90, 0.80), Rgb(0.32, 0.22, 0.13), Rgb(0.26, 0.16, 0.08), Rgb(0.62, 0.52, 0.40), 0.08),
    MOSS("moss", Rgb(0.85, 0.90, 0.80), Rgb(0.14, 0.18, 0.12), Rgb(0.10, 0.14, 0.08), Rgb(0.45, 0.52, 0.40), 0.03),
    NIGHT("night", Rgb(0.11, 0.11, 0.12), Rgb(0.80, 0.78, 0.74), Rgb(0.92, 0.88, 0.80), Rgb(0.50, 0.49, 0.47), 0.0, true);

    val title: String
        get() = when (this) {
            WHITE -> L10n.t("純白", "White")
            CREAM -> L10n.t("クリーム", "Cream")
            PARCHMENT -> L10n.t("羊皮紙", "Parchment")
            SEPIA -> L10n.t("セピア", "Sepia")
            MOSS -> L10n.t("若草", "Moss")
            NIGHT -> L10n.t("夜間", "Night")
        }

    fun ink(ink: Ink): Rgb = when (ink) {
        Ink.TEXT -> text
        Ink.HEADING -> heading
        Ink.MUTED -> muted
    }

    companion object {
        fun of(id: String?) = entries.firstOrNull { it.id == id } ?: CREAM
    }
}

/** The desk the book lies on. */
enum class Desk(
    val id: String, val base: Rgb, val highlight: Rgb, val shadow: Rgb, val grain: Rgb, val accent: Rgb, val ink: Rgb, val isLight: Boolean = false,
) {
    WALNUT("walnut", Rgb(0.24, 0.15, 0.10), Rgb(0.36, 0.23, 0.14), Rgb(0.10, 0.06, 0.04), Rgb(0.16, 0.09, 0.05), Rgb(0.85, 0.69, 0.38), Rgb(0.95, 0.90, 0.80)),
    MARBLE("marble", Rgb(0.88, 0.87, 0.85), Rgb(0.96, 0.95, 0.93), Rgb(0.72, 0.71, 0.70), Rgb(0.60, 0.60, 0.62), Rgb(0.62, 0.48, 0.22), Rgb(0.18, 0.17, 0.16), true),
    LINEN("linen", Rgb(0.13, 0.17, 0.26), Rgb(0.20, 0.25, 0.36), Rgb(0.06, 0.08, 0.14), Rgb(0.24, 0.29, 0.40), Rgb(0.86, 0.74, 0.48), Rgb(0.90, 0.92, 0.96)),
    LEATHER("leather", Rgb(0.33, 0.11, 0.10), Rgb(0.46, 0.17, 0.14), Rgb(0.14, 0.04, 0.04), Rgb(0.22, 0.07, 0.06), Rgb(0.90, 0.75, 0.45), Rgb(0.96, 0.90, 0.84)),
    SLATE("slate", Rgb(0.09, 0.09, 0.10), Rgb(0.16, 0.16, 0.18), Rgb(0.02, 0.02, 0.02), Rgb(0.20, 0.20, 0.22), Rgb(0.80, 0.70, 0.50), Rgb(0.90, 0.90, 0.90)),
    IVORY("ivory", Rgb(0.93, 0.90, 0.83), Rgb(0.98, 0.97, 0.93), Rgb(0.80, 0.76, 0.68), Rgb(0.84, 0.80, 0.72), Rgb(0.55, 0.40, 0.18), Rgb(0.22, 0.18, 0.14), true);

    val title: String
        get() = when (this) {
            WALNUT -> L10n.t("胡桃", "Walnut")
            MARBLE -> L10n.t("大理石", "Marble")
            LINEN -> L10n.t("藍リネン", "Indigo linen")
            LEATHER -> L10n.t("革", "Leather")
            SLATE -> L10n.t("黒曜", "Obsidian")
            IVORY -> L10n.t("象牙", "Ivory")
        }

    /** What is written on the accent colour. */
    val onAccent: Rgb get() = if (isLight) Rgb(1.0, 1.0, 1.0) else Rgb(0.15, 0.10, 0.05)

    companion object {
        fun of(id: String?) = entries.firstOrNull { it.id == id } ?: WALNUT
    }
}

/** The numbers the same generator gives on the iPhone, so that the grain of a desk is the same wood on both. */
class SeededRandom(seed: Long) {
    private var state: ULong = (seed.toULong() * 0x9E3779B97F4A7C15uL) or 1uL

    fun next(): Double {
        state = state xor (state shl 13)
        state = state xor (state shr 7)
        state = state xor (state shl 17)
        return (state % 1_000_000uL).toDouble() / 1_000_000
    }

    fun range(a: Double, b: Double) = a + (b - a) * next()
}
