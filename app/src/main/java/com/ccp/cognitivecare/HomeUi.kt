package com.ccp.cognitivecare

import android.app.DatePickerDialog
import android.app.TimePickerDialog
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Call
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter

private enum class Tab(val label: String, val icon: ImageVector) {
    Home("Home", Icons.Filled.Home),
    Games("Games", Icons.Filled.PlayArrow),
    Reminders("Reminders", Icons.Filled.Notifications),
    Family("Family", Icons.Filled.Favorite),
    Settings("Settings", Icons.Filled.Settings),
}

private val whenFmt = DateTimeFormatter.ofPattern("EEE, d MMM, h:mm a")

private fun syncLabel(state: String) = when (state) {
    "synced" -> "Saved to the server"
    "rejected" -> "Kept on this phone only"
    else -> "On this phone, waiting to sync"
}

private fun dial(ctx: android.content.Context, number: String) =
    ctx.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:$number")))

@Composable
fun HomeShell(ui: UiState, vm: AppViewModel) {
    var tab by remember { mutableStateOf(Tab.Home) }
    Scaffold(
        bottomBar = {
            NavigationBar {
                Tab.values().forEach { t ->
                    NavigationBarItem(selected = tab == t, onClick = { tab = t },
                        icon = { Icon(t.icon, contentDescription = t.label) },
                        label = { Text(t.label, fontSize = 12.sp) })
                }
            }
        },
    ) { pad ->
        Column(Modifier.fillMaxSize().padding(pad)) {
            when (tab) {
                Tab.Home -> HomeTab(ui, vm, onGames = { tab = Tab.Games }, onReminders = { tab = Tab.Reminders })
                Tab.Games -> GamesTab(ui, vm)
                Tab.Reminders -> RemindersTab(ui, vm)
                Tab.Family -> FamilyTab(ui, vm)
                Tab.Settings -> SettingsTab(ui, vm)
            }
        }
    }
    if (ui.emergency != EmergencyUi.Idle) EmergencyDialog(ui, vm)
}

// ------------------------------------------------------------------ home
@Composable
private fun HomeTab(ui: UiState, vm: AppViewModel, onGames: () -> Unit, onReminders: () -> Unit) {
    var confirm by remember { mutableStateOf(false) }
    val next = ui.reminders.mapNotNull { r -> nextOccurrence(r)?.let { r to it } }.minByOrNull { it.second }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(20.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Text("Hello, ${ui.patientName}", style = MaterialTheme.typography.titleLarge)
        Text(LocalDate.now().format(DateTimeFormatter.ofPattern("EEEE, d MMMM yyyy")), style = MaterialTheme.typography.bodyLarge)

        Button(
            onClick = { confirm = true },
            colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.error),
            modifier = Modifier.fillMaxWidth().height(96.dp),
        ) {
            Icon(Icons.Filled.Warning, null); Text("  I NEED HELP", fontSize = 26.sp)
        }

        Card(Modifier.fillMaxWidth(), colors = CardDefaults.cardColors(containerColor = Color.White)) {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text("Next reminder", style = MaterialTheme.typography.titleMedium)
                if (next == null) Text("Nothing planned.") else {
                    Text(next.first.title, style = MaterialTheme.typography.bodyLarge)
                    Text(next.second.atZoneSameInstant(ZoneId.systemDefault()).format(whenFmt))
                }
                TextButton(onClick = onReminders) { Text("See all reminders") }
            }
        }
        Button(onClick = onGames, modifier = Modifier.fillMaxWidth().height(64.dp)) { Text("Play a game", fontSize = 22.sp) }

        if (ui.syncStatus.isNotBlank()) Text(ui.syncStatus, style = MaterialTheme.typography.bodyMedium, color = Color.DarkGray)
    }
    if (confirm) AlertDialog(
        onDismissRequest = { confirm = false },
        title = { Text("Send an alert?") },
        text = { Text("This tells your caregivers you need help. It does NOT call the emergency services. If you are in danger, call ${Config.EMERGENCY_NUMBER}.") },
        confirmButton = { Button(onClick = { confirm = false; vm.sendEmergency() },
            colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.error)) { Text("Yes, send") } },
        dismissButton = { TextButton(onClick = { confirm = false }) { Text("Cancel") } },
    )
}

@Composable
private fun EmergencyDialog(ui: UiState, vm: AppViewModel) {
    val ctx = LocalContext.current
    AlertDialog(
        onDismissRequest = { if (ui.emergency !is EmergencyUi.Sending) vm.dismissEmergency() },
        title = {
            Text(when (ui.emergency) {
                is EmergencyUi.Sending -> "Sending…"
                is EmergencyUi.Sent -> "Your caregivers were told"
                else -> "Could not send the alert"
            })
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.verticalScroll(rememberScrollState())) {
                when (val e = ui.emergency) {
                    is EmergencyUi.Sending -> CircularProgressIndicator()
                    is EmergencyUi.Sent -> Text(e.note)
                    is EmergencyUi.Failed -> Text(e.message)
                    else -> {}
                }
                if (ui.emergency !is EmergencyUi.Sending) {
                    Button(onClick = { dial(ctx, Config.EMERGENCY_NUMBER) },
                        colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.error),
                        modifier = Modifier.fillMaxWidth().height(56.dp)) { Icon(Icons.Filled.Call, null); Text("  Call ${Config.EMERGENCY_NUMBER}") }
                    ui.contacts.filter { !it.phone.isNullOrBlank() }.forEach { c ->
                        OutlinedButton(onClick = { dial(ctx, c.phone!!) }, modifier = Modifier.fillMaxWidth().height(52.dp)) {
                            Icon(Icons.Filled.Call, null); Text("  Call ${c.name}")
                        }
                    }
                }
            }
        },
        confirmButton = { if (ui.emergency !is EmergencyUi.Sending) TextButton(onClick = { vm.dismissEmergency() }) { Text("Close") } },
    )
}

// ------------------------------------------------------------------ reminders
private val KINDS = listOf("medicine", "meal", "appointment", "event", "custom")

@Composable
private fun RemindersTab(ui: UiState, vm: AppViewModel) {
    var adding by remember { mutableStateOf(false) }
    Scaffold(floatingActionButton = {
        FloatingActionButton(onClick = { adding = true }) { Icon(Icons.Filled.Add, "Add reminder") }
    }) { pad ->
        LazyColumn(Modifier.fillMaxSize().padding(pad), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            item { Text("Reminders", style = MaterialTheme.typography.titleLarge) }
            if (ui.reminders.isEmpty()) item { Text("No reminders yet. Tap + to add one.") }
            items(ui.reminders, key = { it.id }) { r ->
                Card(Modifier.fillMaxWidth(), colors = CardDefaults.cardColors(containerColor = Color.White)) {
                    Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Text(r.title, style = MaterialTheme.typography.titleMedium)
                            Text("${r.kind.replaceFirstChar { it.uppercase() }} · " +
                                Time.parse(r.scheduledAt).atZoneSameInstant(ZoneId.systemDefault()).format(whenFmt) +
                                when {
                                    r.recurrenceRule?.contains("DAILY") == true -> " · every day"
                                    r.recurrenceRule?.contains("WEEKLY") == true -> " · every week"
                                    else -> ""
                                })
                            if (!r.notes.isNullOrBlank()) Text(r.notes)
                            Text(syncLabel(r.syncState), fontSize = 14.sp, color = Color.Gray)
                        }
                        IconButton(onClick = { vm.deleteReminder(r.id) }) { Icon(Icons.Filled.Delete, "Delete") }
                    }
                }
            }
        }
    }
    if (adding) AddReminderDialog(onDismiss = { adding = false }) { k, t, n, at, rule ->
        vm.saveReminder(null, k, t, n, at, rule); adding = false
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun AddReminderDialog(onDismiss: () -> Unit, onSave: (String, String, String?, String, String?) -> Unit) {
    val ctx = LocalContext.current
    var title by remember { mutableStateOf("") }
    var notes by remember { mutableStateOf("") }
    var kind by remember { mutableStateOf("medicine") }
    var repeat by remember { mutableStateOf("") }
    var date by remember { mutableStateOf(LocalDate.now()) }
    var time by remember { mutableStateOf(LocalTime.now().plusHours(1).withSecond(0).withNano(0)) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("New reminder") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(title, { title = it }, label = { Text("What") }, singleLine = true)
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    KINDS.take(3).forEach { k -> FilterChip(kind == k, { kind = k }, { Text(k, fontSize = 14.sp) }) }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    KINDS.drop(3).forEach { k -> FilterChip(kind == k, { kind = k }, { Text(k, fontSize = 14.sp) }) }
                }
                OutlinedButton(onClick = {
                    DatePickerDialog(ctx, { _, y, m, d -> date = LocalDate.of(y, m + 1, d) },
                        date.year, date.monthValue - 1, date.dayOfMonth).show()
                }) { Text(date.format(DateTimeFormatter.ofPattern("EEE, d MMM yyyy"))) }
                OutlinedButton(onClick = {
                    TimePickerDialog(ctx, { _, h, m -> time = LocalTime.of(h, m) }, time.hour, time.minute, false).show()
                }) { Text(time.format(DateTimeFormatter.ofPattern("h:mm a"))) }
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    FilterChip(repeat == "", { repeat = "" }, { Text("Once", fontSize = 14.sp) })
                    FilterChip(repeat == "FREQ=DAILY", { repeat = "FREQ=DAILY" }, { Text("Daily", fontSize = 14.sp) })
                    FilterChip(repeat == "FREQ=WEEKLY", { repeat = "FREQ=WEEKLY" }, { Text("Weekly", fontSize = 14.sp) })
                }
                OutlinedTextField(notes, { notes = it }, label = { Text("Note (optional)") })
            }
        },
        confirmButton = {
            TextButton(enabled = title.isNotBlank(), onClick = {
                val at = Time.toIso(ZonedDateTime.of(date, time, ZoneId.systemDefault()).toOffsetDateTime())
                onSave(kind, title, notes.ifBlank { null }, at, repeat.ifBlank { null })
            }) { Text("Save") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}

// ------------------------------------------------------------------ family + memories
@Composable
private fun FamilyTab(ui: UiState, vm: AppViewModel) {
    var addPerson by remember { mutableStateOf(false) }
    var addMemory by remember { mutableStateOf(false) }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item { Text("My family", style = MaterialTheme.typography.titleLarge) }
        items(ui.family, key = { it.id }) { f ->
            Card(Modifier.fillMaxWidth(), colors = CardDefaults.cardColors(containerColor = Color.White)) {
                Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(f.name, style = MaterialTheme.typography.titleMedium)
                        Text(f.relationship)
                        if (!f.description.isNullOrBlank()) Text(f.description)
                    }
                    IconButton(onClick = { vm.deleteFamily(f.id) }) { Icon(Icons.Filled.Delete, "Remove") }
                }
            }
        }
        item { OutlinedButton(onClick = { addPerson = true }, modifier = Modifier.fillMaxWidth().height(52.dp)) { Text("Add a person") } }
        item { Text("My memories", style = MaterialTheme.typography.titleLarge, modifier = Modifier.padding(top = 12.dp)) }
        items(ui.memories, key = { it.id }) { m ->
            Card(Modifier.fillMaxWidth(), colors = CardDefaults.cardColors(containerColor = Color.White)) {
                Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(m.title, style = MaterialTheme.typography.titleMedium)
                        if (m.occurredOn != null) Text(m.occurredOn, color = Color.Gray)
                        if (!m.description.isNullOrBlank()) Text(m.description)
                    }
                    IconButton(onClick = { vm.deleteMemory(m.id) }) { Icon(Icons.Filled.Delete, "Delete") }
                }
            }
        }
        item { OutlinedButton(onClick = { addMemory = true }, modifier = Modifier.fillMaxWidth().height(52.dp)) { Text("Add a memory") } }
        item { Text("Photos are not uploaded yet: only the words are saved.", fontSize = 14.sp, color = Color.Gray) }
    }
    if (addPerson) TwoFieldDialog("Add a person", "Name", "Who are they? (e.g. my son)", "A few words about them",
        onDismiss = { addPerson = false }) { a, b, c -> vm.saveFamily(a, b, c); addPerson = false }
    if (addMemory) TwoFieldDialog("Add a memory", "Title", "Date (optional, e.g. 2019-05-12)", "What happened",
        onDismiss = { addMemory = false }) { a, b, c ->
        vm.saveMemory(a, c, b.takeIf { Regex("""\d{4}-\d{2}-\d{2}""").matches(it) }); addMemory = false
    }
}

@Composable
private fun TwoFieldDialog(
    title: String, l1: String, l2: String, l3: String, onDismiss: () -> Unit,
    onSave: (String, String, String?) -> Unit,
) {
    var a by remember { mutableStateOf("") }
    var b by remember { mutableStateOf("") }
    var c by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss, title = { Text(title) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(a, { a = it }, label = { Text(l1) }, singleLine = true)
                OutlinedTextField(b, { b = it }, label = { Text(l2) }, singleLine = true)
                OutlinedTextField(c, { c = it }, label = { Text(l3) })
            }
        },
        confirmButton = {
            // relationship is required by the server for family members; memories only need a title
            TextButton(enabled = a.isNotBlank() && (title != "Add a person" || b.isNotBlank()),
                onClick = { onSave(a, b, c.ifBlank { null }) }) { Text("Save") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Cancel") } },
    )
}

// ------------------------------------------------------------------ settings
@Composable
private fun SettingsTab(ui: UiState, vm: AppViewModel) {
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(20.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Text("Settings", style = MaterialTheme.typography.titleLarge)
        Text("Sync", style = MaterialTheme.typography.titleMedium)
        Text(ui.syncStatus.ifBlank { "Not synced yet." })
        Text("${ui.pending} change(s) waiting to be sent.")
        Button(onClick = { vm.syncNow() }, modifier = Modifier.fillMaxWidth().height(52.dp)) { Text("Sync now") }
        Text("About", style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = 12.dp))
        Text("This app is a support tool. It does not diagnose, treat or screen for any condition. " +
            "Game scores describe how a game went; they are not medical results. " +
            "The help button alerts your caregivers in the app. It does not call the emergency services (call ${Config.EMERGENCY_NUMBER}).",
            style = MaterialTheme.typography.bodyMedium)
        OutlinedButton(onClick = { vm.signOut() }, modifier = Modifier.fillMaxWidth().height(52.dp).padding(top = 0.dp)) { Text("Sign out") }
    }
}
