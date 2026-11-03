package com.aidenlive.castle.ui.common

import androidx.annotation.PluralsRes
import androidx.annotation.StringRes
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import com.aidenlive.castle.R
import com.aidenlive.castle.data.adapters.AdapterException
import com.aidenlive.castle.data.session.SessionError
import java.util.Locale

/** Text a ViewModel hands to the UI without holding a Context. */
@Immutable
sealed interface UiText {
    data class Res(@StringRes val id: Int, val args: List<Any> = emptyList()) : UiText
    data class Plural(@PluralsRes val id: Int, val count: Int) : UiText

    /** Already a sentence fit to show a person (e.g. a CRP error message or a compatibility reason). */
    data class Raw(val text: String) : UiText

    companion object {
        fun res(@StringRes id: Int, vararg args: Any) = Res(id, args.toList())
    }
}

@Composable
fun UiText.resolve(): String = when (this) {
    is UiText.Res -> stringResource(id, *args.toTypedArray())
    is UiText.Plural -> pluralStringResource(id, count, count)
    is UiText.Raw -> text
}

/** One sentence per adapter failure reason, naming the receiver (spec principle 2). */
fun SessionError.toUiText(receiverName: String): UiText {
    val id = when (reason) {
        AdapterException.Reason.UNREACHABLE -> R.string.error_unreachable
        AdapterException.Reason.NOT_PAIRED -> R.string.error_not_paired
        AdapterException.Reason.PAIRING_REVOKED -> R.string.error_pairing_revoked
        AdapterException.Reason.UNSUPPORTED_COMMAND -> R.string.error_unsupported_command
        AdapterException.Reason.UNSUPPORTED_MEDIA -> R.string.error_unsupported_media
        AdapterException.Reason.CONFLICT -> R.string.error_conflict
        AdapterException.Reason.NOT_FOUND -> return UiText.res(R.string.error_not_found)
        AdapterException.Reason.BUSY -> R.string.error_busy
        AdapterException.Reason.CAST_UNAVAILABLE -> return UiText.res(R.string.error_cast_unavailable)
        AdapterException.Reason.RECEIVER_ERROR -> R.string.error_receiver
    }
    // A receiver's own message is written for people (crp-v1.md #7); prefer it when given.
    val d = detail
    return if (d != null && reason in PERSON_READABLE && d.length in 8..300) UiText.Raw(d) else UiText.res(id, receiverName)
}

private val PERSON_READABLE = setOf(
    AdapterException.Reason.UNSUPPORTED_MEDIA,
    AdapterException.Reason.CONFLICT,
    AdapterException.Reason.UNSUPPORTED_COMMAND,
)

/** `1:02:03` or `2:03`. */
fun formatTime(ms: Long): String {
    val total = (ms.coerceAtLeast(0) / 1000)
    val h = total / 3600
    val m = (total / 60) % 60
    val s = total % 60
    return if (h > 0) String.format(Locale.ROOT, "%d:%02d:%02d", h, m, s) else String.format(Locale.ROOT, "%d:%02d", m, s)
}

/** Spoken form for TalkBack: "1 minute 5 seconds". Kept simple and locale-neutral in digits. */
fun spokenTime(ms: Long): String {
    val total = ms.coerceAtLeast(0) / 1000
    val h = total / 3600
    val m = (total / 60) % 60
    val s = total % 60
    return buildList {
        if (h > 0) add("$h h")
        if (m > 0 || h > 0) add("$m min")
        add("$s s")
    }.joinToString(" ")
}
