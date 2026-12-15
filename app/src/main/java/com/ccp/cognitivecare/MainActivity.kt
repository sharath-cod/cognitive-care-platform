package com.ccp.cognitivecare

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.Typography
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel

class MainActivity : ComponentActivity() {
    private val notifPermission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ReminderScheduler.ensureChannel(this)
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) notifPermission.launch(Manifest.permission.POST_NOTIFICATIONS)

        setContent {
            CareTheme {
                val vm: AppViewModel = viewModel()
                val ui by vm.ui.collectAsStateWithLifecycle()
                Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
                    when (ui.phase) {
                        Phase.Caregiver -> CaregiverScreen(ui, vm)
                        Phase.PatientChoice -> PatientChoiceScreen(ui, vm)
                        Phase.Pin -> PinScreen(ui, vm)
                        Phase.Home -> HomeShell(ui, vm)
                    }
                }
            }
        }
    }
}

// Large, high-contrast defaults: the main user is an older adult.
private val base = Typography()
@Composable
fun CareTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = lightColorScheme(
            primary = Color(0xFF0B5CAD), onPrimary = Color.White,
            secondary = Color(0xFF2E7D32), error = Color(0xFFC62828),
            background = Color(0xFFFAFAF7), surface = Color.White,
        ),
        typography = base.copy(
            bodyLarge = TextStyle(fontSize = 20.sp, lineHeight = 28.sp),
            bodyMedium = TextStyle(fontSize = 18.sp, lineHeight = 26.sp),
            titleLarge = TextStyle(fontSize = 28.sp, lineHeight = 34.sp),
            titleMedium = TextStyle(fontSize = 22.sp, lineHeight = 28.sp),
            labelLarge = TextStyle(fontSize = 20.sp),
        ),
        content = content,
    )
}

@Composable
fun ErrorText(msg: String?) {
    if (msg != null) Text(msg, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodyLarge)
}

@Composable
private fun Page(content: @Composable () -> Unit) {
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(24.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) { content() }
}

// ------------------------------------------------------------------ caregiver sets up the phone (once)
@Composable
fun CaregiverScreen(ui: UiState, vm: AppViewModel) {
    var email by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var name by remember { mutableStateOf("") }
    var register by remember { mutableStateOf(false) }
    Page {
        Spacer(Modifier.height(24.dp))
        Text("Cognitive Care", style = MaterialTheme.typography.titleLarge, color = MaterialTheme.colorScheme.primary)
        Text("A caregiver signs in once to set up this phone. This needs internet.", style = MaterialTheme.typography.bodyLarge)
        if (register) OutlinedTextField(name, { name = it }, label = { Text("Your name") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(email, { email = it }, label = { Text("Email") }, singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email), modifier = Modifier.fillMaxWidth())
        OutlinedTextField(password, { password = it }, label = { Text(if (register) "Password (10+ characters)" else "Password") },
            singleLine = true, visualTransformation = PasswordVisualTransformation(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password), modifier = Modifier.fillMaxWidth())
        ErrorText(ui.error)
        if (ui.busy) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                CircularProgressIndicator(); Text("Connecting… the server can take up to a minute to wake up.")
            }
        }
        Button(
            onClick = { vm.caregiverAuth(email, password, register, name) },
            enabled = !ui.busy && email.isNotBlank() && password.isNotEmpty() && (!register || name.isNotBlank()),
            modifier = Modifier.fillMaxWidth().height(56.dp),
        ) { Text(if (register) "Create account" else "Sign in") }
        TextButton(onClick = { register = !register; vm.clearError() }) {
            Text(if (register) "I already have an account" else "Create a caregiver account")
        }
    }
}

@Composable
fun PatientChoiceScreen(ui: UiState, vm: AppViewModel) {
    var adding by remember { mutableStateOf(ui.patients.isEmpty()) }
    var name by remember { mutableStateOf("") }
    var pin by remember { mutableStateOf("") }
    var consent by remember { mutableStateOf(false) }
    Page {
        Text("Who will use this phone?", style = MaterialTheme.typography.titleLarge)
        if (!adding) {
            ui.patients.forEach { p ->
                Button(onClick = { vm.choosePatient(p) }, modifier = Modifier.fillMaxWidth().height(60.dp)) { Text(p.name) }
            }
            OutlinedButton(onClick = { adding = true }, modifier = Modifier.fillMaxWidth().height(56.dp)) { Text("Add a new person") }
        } else {
            OutlinedTextField(name, { name = it }, label = { Text("Name the person likes to be called") }, singleLine = true, modifier = Modifier.fillMaxWidth())
            OutlinedTextField(pin, { if (it.length <= 6 && it.all(Char::isDigit)) pin = it }, label = { Text("PIN (4 to 6 digits)") },
                singleLine = true, visualTransformation = PasswordVisualTransformation(),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword), modifier = Modifier.fillMaxWidth())
            Row(verticalAlignment = Alignment.CenterVertically) {
                Checkbox(consent, { consent = it })
                Text("The person agrees that their caregivers can see their activity and help with reminders.", Modifier.weight(1f))
            }
            ErrorText(ui.error)
            Button(onClick = { vm.createPatient(name, pin, consent) },
                enabled = !ui.busy && name.isNotBlank() && pin.length >= 4 && consent,
                modifier = Modifier.fillMaxWidth().height(56.dp)) { Text("Save") }
            if (ui.patients.isNotEmpty()) TextButton(onClick = { adding = false }) { Text("Back") }
        }
    }
}

// ------------------------------------------------------------------ daily PIN
@Composable
fun PinScreen(ui: UiState, vm: AppViewModel) {
    var pin by remember { mutableStateOf("") }
    var confirmReset by remember { mutableStateOf(false) }
    Page {
        Spacer(Modifier.height(48.dp))
        Text("Hello, ${ui.patientName}", style = MaterialTheme.typography.titleLarge, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
        Text("Please enter your PIN", style = MaterialTheme.typography.bodyLarge, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(pin, { if (it.length <= 6 && it.all(Char::isDigit)) pin = it }, singleLine = true,
            visualTransformation = PasswordVisualTransformation(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
            textStyle = TextStyle(fontSize = 32.sp, textAlign = TextAlign.Center), modifier = Modifier.fillMaxWidth())
        ErrorText(ui.error)
        if (ui.busy) Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center) { CircularProgressIndicator() }
        Button(onClick = { vm.patientLogin(pin); pin = "" }, enabled = !ui.busy && pin.length >= 4,
            modifier = Modifier.fillMaxWidth().height(64.dp)) { Text("OK", fontSize = 24.sp) }
        TextButton(onClick = { confirmReset = true }, modifier = Modifier.fillMaxWidth()) { Text("Not ${ui.patientName}? Set up this phone again") }
    }
    if (confirmReset) AlertDialog(
        onDismissRequest = { confirmReset = false },
        title = { Text("Set up again?") },
        text = { Text("A caregiver will need to sign in. Saved data not yet synced to the server stays on this phone.") },
        confirmButton = { TextButton(onClick = { confirmReset = false; vm.forgetDevice() }) { Text("Yes, set up again") } },
        dismissButton = { TextButton(onClick = { confirmReset = false }) { Text("Cancel") } },
    )
}
