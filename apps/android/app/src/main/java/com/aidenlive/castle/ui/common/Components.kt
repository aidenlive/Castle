package com.aidenlive.castle.ui.common

import androidx.annotation.DrawableRes
import com.aidenlive.castle.R
import com.aidenlive.castle.core.receiver.ReceiverKind

/*
 * The shared component set lives in ui.components (CastleButton, CastleCard, CastleNotice,
 * CategoryBadge, ScrubBar, StatePanel…). This file keeps the receiver-kind helpers.
 */

/** A receiver's glyph: a screen, with AirPlay's triangle for Apple TV. */
@DrawableRes
fun kindIcon(kind: ReceiverKind): Int = when (kind) {
    ReceiverKind.APPLE_TV -> R.drawable.ic_screen_airplay
    else -> R.drawable.ic_screen
}

fun kindLabel(kind: ReceiverKind): Int = when (kind) {
    ReceiverKind.ROKU -> R.string.kind_roku
    ReceiverKind.CHROMECAST -> R.string.kind_chromecast
    ReceiverKind.APPLE_TV -> R.string.kind_apple_tv
    ReceiverKind.TV -> R.string.kind_tv
    ReceiverKind.OTHER -> R.string.kind_other
}
