package com.aidenlive.castle.ui.home

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.aidenlive.castle.R
import com.aidenlive.castle.ui.common.resolve
import com.aidenlive.castle.ui.theme.CastleSpace

@Composable
fun AddAddressSheet(state: AddAddressState, onAdd: (String) -> Unit, onAdded: (String) -> Unit) {
    var text by rememberSaveable { mutableStateOf("") }
    LaunchedEffect(state) { if (state is AddAddressState.Added) onAdded(state.receiverId) }
    val checking = state is AddAddressState.Checking
    Column(
        Modifier.padding(horizontal = CastleSpace.s5).padding(bottom = CastleSpace.s7),
        verticalArrangement = Arrangement.spacedBy(CastleSpace.s3),
    ) {
        Text(stringResource(R.string.address_title), style = MaterialTheme.typography.headlineSmall)
        Text(stringResource(R.string.address_help), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        OutlinedTextField(
            value = text,
            onValueChange = { text = it.take(64) },
            label = { Text(stringResource(R.string.address_label)) },
            placeholder = { Text("192.168.1.40") },
            singleLine = true,
            enabled = !checking,
            isError = state is AddAddressState.Error,
            supportingText = (state as? AddAddressState.Error)?.let { e ->
                { Text(e.text.resolve(), modifier = Modifier.semantics { liveRegion = LiveRegionMode.Assertive }) }
            },
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, imeAction = ImeAction.Go),
            keyboardActions = KeyboardActions(onGo = { if (!checking) onAdd(text) }),
            modifier = Modifier.fillMaxWidth(),
        )
        Button(onClick = { onAdd(text) }, enabled = !checking && text.isNotBlank(), modifier = Modifier.heightIn(min = 48.dp)) {
            Text(stringResource(if (checking) R.string.address_checking else R.string.address_add))
        }
    }
}
