package app.vibedeck

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

internal val Paper = Color(0xFFFFF3EA)
internal val Quiet = Color(0xFFC9A999)

@Composable
fun ConnectScreen(link: Link) {
    Box(
        Modifier.fillMaxSize().background(Brush.verticalGradient(0.3f to Color(0xFF160D0B), 1f to Color(0xFF5A1E12))).safeDrawingPadding(),
        contentAlignment = Alignment.Center,
    ) {
        Column(Modifier.widthIn(max = 460.dp).fillMaxWidth().verticalScroll(rememberScrollState()).padding(24.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            if (Language.asking) ChooseLanguage() else when (val p = link.phase) {
                is Phase.Pairing -> Pairing(link, p)
                is Phase.Connecting -> {
                    Text(L("Calling {0}…", p.name), color = Paper, fontSize = 26.sp, fontWeight = FontWeight.SemiBold)
                    LinearProgressIndicator(Modifier.fillMaxWidth())
                    Text(L("Keep VibeDeck open on your Mac."), color = Quiet)
                    TextButton({ link.leave() }) { Text(L("Choose another Mac")) }
                }
                else -> Choosing(link)
            }
        }
    }
}

@Composable
private fun Pairing(link: Link, p: Phase.Pairing) {
    Text(L("Does your Mac show this code?"), color = Paper, fontSize = 26.sp, fontWeight = FontWeight.SemiBold)
    Text(p.code.take(3) + " " + p.code.drop(3), color = Color(0xFFFFB03A), fontSize = 60.sp, fontWeight = FontWeight.SemiBold)
    if (p.known) Text(L("You had already paired this Mac. If you didn’t make it forget this phone, cancel."), color = Paper)
    if (p.confirmed) {
        LinearProgressIndicator(Modifier.fillMaxWidth())
        Text(L("Now approve on {0}.", p.name), color = Quiet)
    } else {
        Text(L("Confirm on both devices. If the codes differ, someone may be intercepting the connection."), color = Quiet)
        Button({ link.confirmCode() }) { Text(L("Codes match")) }
    }
    TextButton({ link.leave() }) { Text(L("Cancel")) }
}

@Composable
private fun Choosing(link: Link) {
    var manual by rememberSaveable { mutableStateOf(link.typedAddress.isNotEmpty()) }
    var address by rememberSaveable { mutableStateOf(link.typedAddress) }
    Text(L("Which one is your Mac?"), color = Paper, fontSize = 26.sp, fontWeight = FontWeight.SemiBold)
    link.problem?.let {
        Text(it, color = Paper, modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Color(0x66B3261E)).padding(14.dp))
    }
    link.macs.forEach { m ->
        Row(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(Color(0x1FFFFFFF)).clickable { link.connect(m) }.padding(18.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f)) {
                Text(m.name, color = Paper, fontSize = 18.sp, fontWeight = FontWeight.Medium)
                Text(m.host, color = Quiet, fontSize = 14.sp)
            }
            Box(Modifier.size(12.dp).clip(RoundedCornerShape(4.dp)).background(Color(0xFFFF6A3D)))
        }
    }
    if (link.macs.isEmpty()) {
        LinearProgressIndicator(Modifier.fillMaxWidth())
        Text(L("Searching the network. Open VibeDeck on your Mac and use the same Wi-Fi on both."), color = Quiet)
    }
    if (manual) {
        val go = { link.connectManually(address) }
        OutlinedTextField(address, { address = it }, Modifier.fillMaxWidth(), label = { Text(L("Mac address on the network")) }, placeholder = { Text("192.168.0.10") }, singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, imeAction = ImeAction.Go), keyboardActions = KeyboardActions(onGo = { go() }))
        Button(go, enabled = address.isNotBlank()) { Text(L("Connect")) }
    } else TextButton({ manual = true }) { Text(L("Enter the address")) }
    TextButton({ Language.asking = true }) { Text(L("Language")) }
}
