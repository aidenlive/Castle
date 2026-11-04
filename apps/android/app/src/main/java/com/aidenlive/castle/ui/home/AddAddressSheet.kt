package com.aidenlive.castle.ui.home

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import com.aidenlive.castle.R
import com.aidenlive.castle.ui.common.resolve
import com.aidenlive.castle.ui.components.CastleButton
import com.aidenlive.castle.ui.components.CastleTextField
import com.aidenlive.castle.ui.components.SheetTitle

/** Sheet content: add a TV by its IP address. Laid out by CastleSheet's column. */
@Composable
fun AddAddressSheet(state: AddAddressState, onAdd: (String) -> Unit, onAdded: (String) -> Unit) {
    var text by rememberSaveable { mutableStateOf("") }
    LaunchedEffect(state) { if (state is AddAddressState.Added) onAdded(state.receiverId) }
    val checking = state is AddAddressState.Checking
    SheetTitle(stringResource(R.string.address_title), subtitle = stringResource(R.string.address_help))
    CastleTextField(
        value = text,
        onValueChange = { text = it.take(64) },
        label = stringResource(R.string.address_label),
        placeholder = "192.168.1.40",
        enabled = !checking,
        error = (state as? AddAddressState.Error)?.text?.resolve(),
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, imeAction = ImeAction.Go),
        keyboardActions = KeyboardActions(onGo = { if (!checking && text.isNotBlank()) onAdd(text) }),
        modifier = Modifier.fillMaxWidth(),
    )
    CastleButton(
        text = stringResource(if (checking) R.string.address_checking else R.string.address_add),
        onClick = { onAdd(text) },
        enabled = text.isNotBlank(),
        loading = checking,
        modifier = Modifier.fillMaxWidth(),
    )
}
