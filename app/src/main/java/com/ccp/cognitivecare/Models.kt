package com.ccp.cognitivecare

import org.json.JSONObject

data class PatientInfo(val id: String, val name: String)

private fun JSONObject.str(key: String): String? = if (isNull(key) || !has(key)) null else optString(key)

data class Reminder(
    val id: String,
    val kind: String,
    val title: String,
    val notes: String?,
    val scheduledAt: String,
    val recurrenceRule: String?,
    val isActive: Boolean,
    val syncState: String,
) {
    companion object {
        fun from(o: JSONObject) = Reminder(
            id = o.getString("id"), kind = o.optString("kind", "custom"), title = o.optString("title"),
            notes = o.str("notes"), scheduledAt = o.optString("scheduled_at"),
            recurrenceRule = o.str("recurrence_rule"), isActive = o.optBoolean("is_active", true),
            syncState = o.optString("sync_state", "synced"),
        )
    }
}

data class Memory(
    val id: String, val title: String, val description: String?, val occurredOn: String?, val syncState: String,
) {
    companion object {
        fun from(o: JSONObject) = Memory(
            o.getString("id"), o.optString("title"), o.str("description"), o.str("occurred_on"),
            o.optString("sync_state", "synced"),
        )
    }
}

data class Family(
    val id: String, val name: String, val relationship: String, val description: String?, val syncState: String,
) {
    companion object {
        fun from(o: JSONObject) = Family(
            o.getString("id"), o.optString("name"), o.optString("relationship_label"), o.str("description"),
            o.optString("sync_state", "synced"),
        )
    }
}

data class Contact(val name: String, val phone: String?, val relationship: String?, val isPrimary: Boolean) {
    companion object {
        fun from(o: JSONObject) = Contact(
            o.optString("display_name"), o.str("phone"), o.str("relationship_label"), o.optBoolean("is_primary"),
        )
    }
}

/** One finished game, ready to be queued for sync. */
data class GameOutcome(
    val gameCode: String,
    val difficulty: Int,
    val startedAt: String,
    val endedAt: String,
    val correct: Int,
    val total: Int,
    val errors: Int,
    val avgResponseMs: Double?,
) {
    val accuracy: Double get() = if (total <= 0) 0.0 else (correct.toDouble() / total).coerceIn(0.0, 1.0)
}

data class SyncReport(val rejected: Int = 0, val conflicts: Int = 0)
