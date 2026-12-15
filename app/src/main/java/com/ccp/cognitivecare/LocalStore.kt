package com.ccp.cognitivecare

import android.content.Context
import java.util.UUID

/**
 * Small on-device key/value storage. Everything a patient creates lives here first (offline-first).
 * Data is kept per patient id so two patients on one phone never share records.
 * The API token is deliberately NOT stored: it lives in memory only.
 */
class LocalStore(ctx: Context) {
    private val sp = ctx.applicationContext.getSharedPreferences("ccp_store", Context.MODE_PRIVATE)

    val patientId: String? get() = sp.getString("patient_id", null)
    val patientName: String? get() = sp.getString("patient_name", null)

    fun setPatient(id: String, name: String) {
        sp.edit().putString("patient_id", id).putString("patient_name", name).apply()
    }

    fun clearPatient() {
        sp.edit().remove("patient_id").remove("patient_name").apply()
    }

    val deviceUuid: String
        get() = sp.getString("device_uuid", null) ?: UUID.randomUUID().toString().also {
            sp.edit().putString("device_uuid", it).apply()
        }

    fun get(pid: String, name: String): String? = sp.getString("$pid.$name", null)

    fun put(pid: String, name: String, value: String?) {
        sp.edit().apply { if (value == null) remove("$pid.$name") else putString("$pid.$name", value) }.apply()
    }

    /** Scheduled alarm ids, so they can be cancelled before re-scheduling. */
    var alarmIds: Set<String>
        get() = sp.getStringSet("alarm_ids", emptySet()) ?: emptySet()
        set(v) { sp.edit().putStringSet("alarm_ids", v).apply() }
}
