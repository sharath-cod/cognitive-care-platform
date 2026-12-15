package com.ccp.cognitivecare

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

enum class Phase { Caregiver, PatientChoice, Pin, Home }

sealed interface EmergencyUi {
    data object Idle : EmergencyUi
    data object Sending : EmergencyUi
    data class Sent(val note: String) : EmergencyUi
    data class Failed(val message: String) : EmergencyUi
}

data class UiState(
    val phase: Phase = Phase.Caregiver,
    val busy: Boolean = false,
    val error: String? = null,
    val patients: List<PatientInfo> = emptyList(),
    val patientName: String = "",
    val reminders: List<Reminder> = emptyList(),
    val memories: List<Memory> = emptyList(),
    val family: List<Family> = emptyList(),
    val contacts: List<Contact> = emptyList(),
    val pending: Int = 0,
    val syncStatus: String = "",
    val levels: Map<String, Int> = emptyMap(),
    val emergency: EmergencyUi = EmergencyUi.Idle,
)

class AppViewModel(app: Application) : AndroidViewModel(app) {
    private val store = LocalStore(app)
    private val pins = PinVerifier(app)
    private val api = ApiClient()
    private var repo: Repository? = null
    private var syncJob: Job? = null

    private val _ui = MutableStateFlow(UiState())
    val ui: StateFlow<UiState> = _ui.asStateFlow()

    init {
        val pid = store.patientId
        _ui.value = UiState(phase = if (pid == null) Phase.Caregiver else Phase.Pin, patientName = store.patientName.orEmpty())
    }

    private fun fail(msg: String) = _ui.update { it.copy(error = msg) }
    fun clearError() = _ui.update { it.copy(error = null) }

    /** Runs [block] with a busy flag and turns failures into plain-language messages. */
    private fun guarded(block: suspend () -> Unit) {
        viewModelScope.launch {
            _ui.update { it.copy(busy = true, error = null) }
            try {
                block()
            } catch (e: CancellationException) {
                throw e
            } catch (e: ApiException) {
                fail(if (e.code == "pin_locked") "Too many wrong PINs. Please wait a while or ask your caregiver." else e.message.orEmpty())
            } catch (e: NetworkException) {
                fail(e.message ?: "No internet connection.")
            } catch (e: Exception) {
                fail("Something went wrong. Please try again.")
            } finally {
                _ui.update { it.copy(busy = false) }
            }
        }
    }

    // ------------------------------------------------------------ device setup (caregiver, needs internet once)
    fun caregiverAuth(email: String, password: String, register: Boolean, name: String) = guarded {
        if (register) api.registerCaregiver(email.trim(), password, name.trim()) else api.caregiverLogin(email.trim(), password)
        val list = api.listPatients()
        _ui.update { it.copy(patients = list, phase = Phase.PatientChoice) }
    }

    fun choosePatient(p: PatientInfo) {
        store.setPatient(p.id, p.name)
        api.token = null // the caregiver token must not stay on the patient's phone
        _ui.update { it.copy(patientName = p.name, phase = Phase.Pin, error = null) }
    }

    fun createPatient(name: String, pin: String, consent: Boolean) = guarded {
        val p = api.createPatient(name.trim(), pin, consent)
        pins.set(p.id, pin)
        choosePatient(p)
    }

    fun forgetDevice() {
        syncJob?.cancel()
        store.patientId?.let { pins.forget(it) }
        store.clearPatient()
        api.token = null
        repo = null
        ReminderScheduler.rescheduleAll(getApplication())
        _ui.value = UiState(phase = Phase.Caregiver)
    }

    // ------------------------------------------------------------ daily sign-in (patient PIN)
    fun patientLogin(pin: String) {
        val pid = store.patientId ?: return
        guarded {
            var offline = false
            try {
                val r = api.patientLogin(pid, pin)
                api.token = r.getString("access_token")
                pins.set(pid, pin)
            } catch (e: ApiException) {
                if (e.status == 401) { fail("Wrong PIN. Please try again."); return@guarded }
                throw e
            } catch (e: NetworkException) {
                when (pins.verify(pid, pin)) {
                    PinResult.OK -> offline = true
                    PinResult.WRONG -> { fail("Wrong PIN. Please try again."); return@guarded }
                    PinResult.LOCKED -> { fail("Too many wrong PINs. Please wait a while or ask your caregiver."); return@guarded }
                    PinResult.NOT_SET -> { fail("The first sign-in on this phone needs internet."); return@guarded }
                }
            }
            openSession(pid, offline)
        }
    }

    private fun openSession(pid: String, offline: Boolean) {
        repo = Repository(store, api, pid)
        refresh()
        _ui.update {
            it.copy(phase = Phase.Home, emergency = EmergencyUi.Idle,
                syncStatus = if (offline) "Offline. Sign in while online to sync." else "")
        }
        ReminderScheduler.rescheduleAll(getApplication())
        syncJob?.cancel()
        syncJob = viewModelScope.launch {
            if (!offline) syncQuiet()
            while (true) {
                delay(60_000)
                syncQuiet()
            }
        }
    }

    fun signOut() {
        syncJob?.cancel()
        api.token = null
        repo = null
        _ui.update { UiState(phase = Phase.Pin, patientName = it.patientName) }
    }

    // ------------------------------------------------------------ data
    private fun refresh() {
        val r = repo ?: return
        _ui.update {
            it.copy(reminders = r.reminders(), memories = r.memories(), family = r.family(),
                contacts = r.contacts(), pending = r.pendingCount(), levels = r.levels())
        }
    }

    private fun afterWrite() {
        refresh()
        ReminderScheduler.rescheduleAll(getApplication())
        viewModelScope.launch { syncQuiet() }
    }

    fun saveReminder(id: String?, kind: String, title: String, notes: String?, scheduledAt: String, recurrence: String?) {
        repo?.saveReminder(id, kind, title.trim(), notes?.trim(), scheduledAt, recurrence); afterWrite()
    }
    fun deleteReminder(id: String) { repo?.delete(Repository.REMINDER, id); afterWrite() }

    fun saveMemory(title: String, description: String?, occurredOn: String?) {
        repo?.saveMemory(null, title.trim(), description?.trim(), occurredOn); afterWrite()
    }
    fun deleteMemory(id: String) { repo?.delete(Repository.MEMORY, id); afterWrite() }

    fun saveFamily(name: String, relationship: String, description: String?) {
        repo?.saveFamily(null, name.trim(), relationship.trim(), description?.trim()); afterWrite()
    }
    fun deleteFamily(id: String) { repo?.delete(Repository.FAMILY, id); afterWrite() }

    fun level(code: String): Int = repo?.level(code) ?: 1

    fun recordGame(g: GameOutcome) {
        repo?.recordGame(g); refresh()
        viewModelScope.launch { syncQuiet() }
    }

    // ------------------------------------------------------------ sync
    fun syncNow() { viewModelScope.launch { syncQuiet(manual = true) } }

    private suspend fun syncQuiet(manual: Boolean = false) {
        val r = repo ?: return
        if (api.token == null) {
            _ui.update { it.copy(syncStatus = "Offline. Sign in while online to sync.") }
            return
        }
        try {
            val rep = r.sync()
            refresh()
            ReminderScheduler.rescheduleAll(getApplication())
            val msg = when {
                rep.rejected > 0 -> "${rep.rejected} change(s) were refused by the server and stay on this phone only."
                _ui.value.pending > 0 -> "Waiting to sync…"
                else -> "All saved. Synced just now."
            }
            _ui.update { it.copy(syncStatus = msg) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: NetworkException) {
            _ui.update { it.copy(syncStatus = "No connection. Your data is safe on this phone and will sync later.") }
        } catch (e: ApiException) {
            if (e.status == 401) {
                api.token = null
                _ui.update { it.copy(syncStatus = "Sign in again while online to sync.") }
            } else {
                _ui.update { it.copy(syncStatus = "Sync problem: ${e.message}") }
            }
        } catch (e: Exception) {
            _ui.update { it.copy(syncStatus = "Sync problem. Will try again.") }
        }
    }

    // ------------------------------------------------------------ emergency
    fun sendEmergency() {
        val pid = store.patientId ?: return
        viewModelScope.launch {
            _ui.update { it.copy(emergency = EmergencyUi.Sending) }
            val callMsg = "Could not reach your caregivers. CALL ${Config.EMERGENCY_NUMBER} now."
            if (api.token == null) {
                _ui.update { it.copy(emergency = EmergencyUi.Failed(callMsg)) }
                return@launch
            }
            repeat(3) { attempt ->
                try {
                    val r = api.emergencyAlert(pid, "Needs help", null, null)
                    _ui.update { it.copy(emergency = EmergencyUi.Sent(r.optString("note", "Caregivers have been notified. If in danger, call 112."))) }
                    return@launch
                } catch (e: CancellationException) {
                    throw e
                } catch (e: NetworkException) {
                    if (attempt < 2) delay(2000)
                } catch (e: Exception) {
                    _ui.update { it.copy(emergency = EmergencyUi.Failed(callMsg)) }
                    return@launch
                }
            }
            _ui.update { it.copy(emergency = EmergencyUi.Failed(callMsg)) }
        }
    }

    fun dismissEmergency() = _ui.update { it.copy(emergency = EmergencyUi.Idle) }
}
