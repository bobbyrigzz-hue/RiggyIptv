@file:Suppress("DEPRECATION")

package com.riggyiptv.app.ui

import android.content.ActivityNotFoundException
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.List
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.core.Playlist
import com.riggyiptv.app.core.PlaylistType
import com.riggyiptv.app.core.XtreamParser
import kotlinx.coroutines.delay

@Composable
fun PlaylistsScreen(vm: AppViewModel) {
    Column(Modifier.fillMaxSize()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            ScreenTitle("Playlists", Section.PLAYLISTS)
            Spacer(Modifier.width(12.dp))
            Text("Saved on this device only, encrypted. No RiggyIPTV account.", color = Riggy.Dim, fontSize = 13.sp)
            Spacer(Modifier.weight(1f))
            TvButton("Add playlist", { vm.push(Screen.EditPlaylist(null)) }, icon = Icons.Filled.Add, focusKey = "first:PLAYLISTS", style = ButtonStyle.Primary)
            Spacer(Modifier.width(8.dp))
            TvButton("Add from phone", { vm.push(Screen.EditPlaylist(null)) }, focusKey = "playlists:phone")
        }
        Spacer(Modifier.height(12.dp))
        if (vm.playlists.isEmpty()) {
            MessageState(
                "No playlists yet",
                "Add an Xtream Codes login, an M3U playlist link or an M3U file from your provider. Only add playlists you're authorised to use: RiggyIPTV doesn't supply any channels.",
                icon = sectionIcon(Section.PLAYLISTS)
            )
            return@Column
        }
        LazyColumn(
            state = vm.listState("playlists"),
            verticalArrangement = Arrangement.spacedBy(10.dp),
            contentPadding = PaddingValues(start = 4.dp, end = 8.dp, bottom = 24.dp, top = 4.dp)
        ) {
            items(vm.playlists, key = { it.id }) { p -> PlaylistRow(vm, p) }
        }
    }
}

@Composable
private fun PlaylistRow(vm: AppViewModel, p: Playlist) {
    val active = vm.activePlaylist?.id == p.id
    var confirmDelete by remember { mutableStateOf(false) }
    LaunchedEffect(confirmDelete) {
        if (confirmDelete) { delay(5_000); confirmDelete = false }
    }
    val details = buildList {
        add(p.type.label)
        if (p.type == PlaylistType.XTREAM) add(p.username)
        if (p.expiresAt > 0) add("Expires ${XtreamParser.formatDate(p.expiresAt)}")
        if (p.epgUrl.isNotBlank()) add("Custom TV guide")
    }.filter { it.isNotBlank() }.joinToString("  ·  ")
    val expired = p.expiresAt in 1 until System.currentTimeMillis()

    Row(
        Modifier.fillMaxWidth().background(Riggy.Panel, RoundedCornerShape(14.dp)).padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(Icons.Outlined.List, null, tint = Color.White, modifier = Modifier.size(26.dp))
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(p.name, color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (active) {
                    Spacer(Modifier.width(8.dp))
                    Icon(Icons.Filled.CheckCircle, "In use", tint = Riggy.Green, modifier = Modifier.size(18.dp))
                    Text(" In use", color = Riggy.Green, fontSize = 13.sp)
                }
            }
            Text(details, color = Riggy.Muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (expired) Text("This account has expired. Contact your provider to renew it.", color = Color(0xFFFF9EA2), fontSize = 13.sp)
            if (p.isInsecureHttp) Text("Uses plain HTTP (not encrypted) because that's what this provider offers.", color = Riggy.Amber, fontSize = 13.sp)
        }
        Spacer(Modifier.width(10.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (!active) TvButton("Use", { vm.selectPlaylist(p) }, focusKey = "pl:${p.id}", style = ButtonStyle.Primary)
            TvButton("Update", { vm.updateContent(p) }, icon = Icons.Filled.Refresh, focusKey = if (active) "pl:${p.id}" else "pl:${p.id}:refresh")
            TvButton("Edit", { vm.push(Screen.EditPlaylist(p.id)) }, icon = Icons.Outlined.Edit, focusKey = "pl:${p.id}:edit")
            TvButton(
                if (confirmDelete) "Press again to delete" else "Delete",
                { if (confirmDelete) { vm.deletePlaylist(p) } else { confirmDelete = true } },
                icon = Icons.Filled.Delete, focusKey = "pl:${p.id}:delete", style = ButtonStyle.Danger
            )
        }
    }
}

private enum class AddKind(val label: String) { XTREAM("Xtream Codes"), URL("M3U link"), FILE("M3U file") }

@Composable
fun EditPlaylistScreen(vm: AppViewModel, playlistId: String?) {
    val editing = remember(playlistId) { vm.playlists.firstOrNull { it.id == playlistId } }
    val screenKey = Screen.EditPlaylist(playlistId).key
    LaunchedEffect(Unit) { vm.clearFormError() }

    val draft = remember { vm.draft }
    var kind by remember {
        mutableStateOf(
            when (editing?.type) {
                PlaylistType.M3U_URL -> AddKind.URL
                PlaylistType.M3U_FILE -> AddKind.FILE
                PlaylistType.XTREAM -> AddKind.XTREAM
                null -> AddKind.entries.firstOrNull { it.name == draft.kind } ?: AddKind.XTREAM
            }
        )
    }
    var name by remember { mutableStateOf(if (editing != null) editing.name else draft.name) }
    var server by remember { mutableStateOf(if (editing == null) draft.server else if (editing.type == PlaylistType.XTREAM) editing.source else "") }
    var username by remember { mutableStateOf(if (editing != null) editing.username else draft.username) }
    var password by remember { mutableStateOf(if (editing == null) draft.password else "") }
    var url by remember { mutableStateOf(if (editing == null) draft.url else if (editing.type == PlaylistType.M3U_URL) editing.source else "") }
    var epgUrl by remember { mutableStateOf(if (editing != null) editing.epgUrl else draft.epg) }
    if (editing == null) SideEffect { draft.kind = kind.name; draft.name = name; draft.server = server; draft.username = username; draft.password = password; draft.url = url; draft.epg = epgUrl }

    val getContent = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri: Uri? ->
        if (uri != null) vm.importM3uFile(uri, name, epgUrl)
    }
    val openDocument = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
        if (uri != null) vm.importM3uFile(uri, name, epgUrl)
    }
    fun pickFile() {
        try {
            openDocument.launch(arrayOf("*/*"))
        } catch (_: ActivityNotFoundException) {
            try {
                getContent.launch("*/*")
            } catch (_: ActivityNotFoundException) {
                vm.reportFilePickerMissing()
            }
        }
    }

    // After Done the remote is on what comes next, if that's still to be filled in.
    fun next(vararg fields: Pair<String, String>) = vm.focus.request(fields.firstOrNull { it.second.isBlank() }?.first ?: "add:save")

    val busy = vm.busy
    // What went wrong stands above the buttons, which it moves down: both stay in sight.
    val scroll = rememberScrollState()
    LaunchedEffect(vm.formError, busy) { if (vm.formError != null || busy != null) { delay(60); scroll.animateScrollTo(scroll.maxValue) } }
    Row(Modifier.fillMaxSize()) {
    Column(
        Modifier.weight(1f).fillMaxHeight().verticalScroll(scroll).padding(end = 12.dp, bottom = 40.dp)
    ) {
        ScreenTitle(if (editing == null) "Add playlist" else "Edit ${editing.name}", Section.PLAYLISTS)
        Text(
            "No RiggyIPTV account is needed. Details are stored only on this device, encrypted with the Android Keystore. Only add playlists you're authorised to use.",
            color = Riggy.Muted, fontSize = 14.sp, modifier = Modifier.widthIn(max = 640.dp)
        )
        Spacer(Modifier.height(14.dp))

        if (editing == null) {
            Text("Enter it with the remote, or scan the QR code on the right with your phone.", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(8.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                AddKind.entries.forEachIndexed { i, k ->
                    GroupPill(k.label, kind == k, { kind = k; vm.clearFormError() }, focusKey = if (i == 0) "first:$screenKey" else "add:kind:${k.name}")
                }
            }
            Spacer(Modifier.height(14.dp))
        }

        Column(Modifier.widthIn(max = 560.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            val firstFieldKey = if (editing != null) "first:$screenKey" else "add:name"
            TvTextField(name, { name = it }, "Playlist name (optional)", focusKey = firstFieldKey, placeholder = "For example: Living room")
            when (kind) {
                AddKind.XTREAM -> {
                    TvTextField(server, { server = it }, "Server address", focusKey = "add:server", placeholder = "http://example.com:8080", keyboardType = KeyboardType.Uri, onDone = { if (editing == null && server.isNotBlank()) next("add:user" to username, "add:pass" to password) })
                    // As an address, so the keyboard doesn't make words of it.
                    TvTextField(username, { username = it }, "Username", focusKey = "add:user", keyboardType = KeyboardType.Email, onDone = { if (editing == null && username.isNotBlank()) next("add:pass" to password) })
                    TvTextField(
                        password, { password = it }, if (editing != null) "Password (leave blank to keep the saved one)" else "Password",
                        focusKey = "add:pass", password = true, onDone = { if (password.isNotBlank()) next() }
                    )
                }
                AddKind.URL -> {
                    TvTextField(url, { url = it }, "M3U / M3U8 playlist link", focusKey = "add:url", placeholder = "https://…/playlist.m3u", keyboardType = KeyboardType.Uri, onDone = { if (url.isNotBlank()) next() })
                    Text("Tip: an Xtream \"get.php\" link is added as Xtream Codes automatically, so movies and series work too.", color = Riggy.Dim, fontSize = 13.sp)
                }
                AddKind.FILE -> {
                    if (editing != null) {
                        Text("The playlist file can't be changed. To use a different file, add it as a new playlist.", color = Riggy.Muted, fontSize = 14.sp)
                    } else {
                        Text(
                            "Choose an .m3u or .m3u8 file stored on this device. On Fire TV you may need a file manager app installed for this to work; adding the playlist by its link is usually easier.",
                            color = Riggy.Muted, fontSize = 14.sp
                        )
                    }
                }
            }
            TvTextField(
                epgUrl, { epgUrl = it }, "TV guide (XMLTV) address, optional", focusKey = "add:epg",
                placeholder = if (kind == AddKind.XTREAM) "Leave blank to use your provider's guide" else "https://…/guide.xml.gz",
                keyboardType = KeyboardType.Uri, imeAction = ImeAction.Done
            )
        }

        Spacer(Modifier.height(14.dp))
        vm.formError?.let {
            Text(it, color = Color(0xFFFF9EA2), fontSize = 15.sp, modifier = Modifier.widthIn(max = 640.dp))
            Spacer(Modifier.height(10.dp))
        }
        if (busy != null) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                CircularProgressIndicator(color = Riggy.AccentBright, strokeWidth = 2.dp, modifier = Modifier.size(20.dp))
                Spacer(Modifier.width(10.dp))
                Text(busy, color = Riggy.Muted, fontSize = 15.sp)
            }
            Spacer(Modifier.height(10.dp))
        }
        // Down from the last field always leads to the first button, not to Cancel because that's nearer to the field's middle.
        val door = remember { Door() }
        Row(Modifier.door(door), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            val label = when {
                editing != null && kind == AddKind.FILE -> "Save"
                kind == AddKind.XTREAM -> "Sign in and save"
                kind == AddKind.URL -> "Download and save"
                else -> "Choose file"
            }
            TvButton(
                label,
                {
                    when {
                        editing != null && kind == AddKind.FILE -> vm.saveDetailsOnly(editing, name, epgUrl)
                        kind == AddKind.XTREAM -> vm.saveXtream(editing, name, server, username, password, epgUrl)
                        kind == AddKind.URL -> vm.saveM3uUrl(editing, name, url, epgUrl)
                        else -> pickFile()
                    }
                },
                // It stays as it is while it's busy: turned off, it would lose the remote to the top of the page.
                Modifier.behind(door), focusKey = "add:save", style = ButtonStyle.Primary
            )
            TvButton("Cancel", { vm.back() }, focusKey = "add:cancel")
        }
    }
    if (editing == null) {
        Spacer(Modifier.width(14.dp))
        PhonePairingPanel(vm, Modifier.width(262.dp).fillMaxHeight())
    }
    }
}
