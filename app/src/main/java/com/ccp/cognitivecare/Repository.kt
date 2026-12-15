package com.ccp.cognitivecare

import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/**
 * Offline-first data layer for ONE patient. Every write goes to the phone first and into a queue;
 * [sync] sends the queue to POST /sync/push and then pulls changes with GET /sync/pull.
 * A failed sync NEVER deletes local data (see docs/SYNC.md).
 */
class Repository(
    private val store: LocalStore,
    private val api: ApiClient,
    val patientId: String,
) {
    companion object {
        const val REMINDER = "reminder"
        const val MEMORY = "memory_record"
        const val FAMILY = "family_member"

        private val BUCKET = mapOf(REMINDER to "reminders", MEMORY to "memory_records", FAMILY to "family_members")
        private val FIELDS = mapOf(
            REMINDER to listOf("kind", "title", "notes", "scheduled_at", "recurrence_rule", "is_active"),
            MEMORY to listOf("title", "description", "media_uri", "occurred_on"),
            FAMILY to listOf("name", "relationship_label", "description", "photo_uri"),
        )
        private const val BATCH = 200
    }

    // ------------------------------------------------------------ raw storage
    private fun objs(name: String): MutableList<JSONObject> {
        val a = JSONArray(store.get(patientId, name) ?: "[]")
        return MutableList(a.length()) { a.getJSONObject(it) }
    }

    private fun write(name: String, list: List<JSONObject>) =
        store.put(patientId, name, JSONArray(list).toString())

    // ------------------------------------------------------------ reads
    @Synchronized fun reminders(): List<Reminder> =
        objs("reminders").map { Reminder.from(it) }.sortedBy { Time.parse(it.scheduledAt) }

    @Synchronized fun memories(): List<Memory> =
        objs("memory_records").map { Memory.from(it) }.sortedByDescending { it.occurredOn ?: "" }

    @Synchronized fun family(): List<Family> = objs("family_members").map { Family.from(it) }.sortedBy { it.name }

    @Synchronized fun contacts(): List<Contact> =
        JSONArray(store.get(patientId, "contacts") ?: "[]").let { a -> List(a.length()) { Contact.from(a.getJSONObject(it)) } }

    @Synchronized fun pendingCount(): Int = objs("queue").size

    // ------------------------------------------------------------ writes
    @Synchronized fun saveReminder(
        id: String?, kind: String, title: String, notes: String?, scheduledAt: String,
        recurrence: String?, active: Boolean = true,
    ) {
        val o = JSONObject().put("id", id ?: UUID.randomUUID().toString())
            .put("kind", kind).put("title", title).put("scheduled_at", scheduledAt).put("is_active", active)
        if (!notes.isNullOrBlank()) o.put("notes", notes)
        if (!recurrence.isNullOrBlank()) o.put("recurrence_rule", recurrence)
        upsert(REMINDER, o)
    }

    @Synchronized fun saveMemory(id: String?, title: String, description: String?, occurredOn: String?) {
        val o = JSONObject().put("id", id ?: UUID.randomUUID().toString()).put("title", title)
        if (!description.isNullOrBlank()) o.put("description", description)
        if (!occurredOn.isNullOrBlank()) o.put("occurred_on", occurredOn)
        upsert(MEMORY, o)
    }

    @Synchronized fun saveFamily(id: String?, name: String, relationship: String, description: String?) {
        val o = JSONObject().put("id", id ?: UUID.randomUUID().toString())
            .put("name", name).put("relationship_label", relationship)
        if (!description.isNullOrBlank()) o.put("description", description)
        upsert(FAMILY, o)
    }

    @Synchronized fun delete(type: String, id: String) {
        val name = BUCKET.getValue(type)
        write(name, objs(name).filter { it.optString("id") != id })
        enqueue(type, "delete", id, JSONObject())
    }

    private fun upsert(type: String, o: JSONObject) {
        val name = BUCKET.getValue(type)
        val id = o.getString("id")
        o.put("sync_state", "local_only").put("updated_at", Time.nowIso())
        val list = objs(name)
        val idx = list.indexOfFirst { it.optString("id") == id }
        if (idx >= 0) list[idx] = o else list.add(o)
        write(name, list)
        val data = JSONObject()
        FIELDS.getValue(type).forEach { f -> if (o.has(f) && !o.isNull(f)) data.put(f, o.get(f)) }
        enqueue(type, "upsert", id, data)
    }

    private fun enqueue(type: String, op: String, id: String, data: JSONObject) {
        val q = objs("queue")
        q.add(JSONObject().put("client_op_id", UUID.randomUUID().toString()).put("entity_type", type)
            .put("op", op).put("entity_id", id).put("client_modified_at", Time.nowIso()).put("data", data))
        write("queue", q)
    }

    // ------------------------------------------------------------ games + adaptive difficulty
    /** Current level (1-5) for a game. Moves by ONE step, and only after a run of good/poor sessions. */
    @Synchronized fun level(code: String): Int =
        JSONObject(store.get(patientId, "levels") ?: "{}").optJSONObject(code)?.optInt("level", 1) ?: 1

    @Synchronized fun levels(): Map<String, Int> {
        val o = JSONObject(store.get(patientId, "levels") ?: "{}")
        return o.keys().asSequence().associateWith { o.getJSONObject(it).optInt("level", 1) }
    }

    @Synchronized fun recordGame(g: GameOutcome) {
        val id = UUID.randomUUID().toString()
        val result = JSONObject().put("score", (g.accuracy * 100).toInt()).put("accuracy", g.accuracy)
            .put("error_count", g.errors).put("completed", true).put("ended_at", g.endedAt)
        if (g.avgResponseMs != null) result.put("avg_response_ms", g.avgResponseMs)
        enqueue("game_session", "upsert", id, JSONObject()
            .put("game_code", g.gameCode).put("difficulty", g.difficulty)
            .put("started_at", g.startedAt).put("result", result))

        // adapt difficulty: 3 good sessions in a row -> up one; 2 poor in a row -> down one
        val all = JSONObject(store.get(patientId, "levels") ?: "{}")
        val s = all.optJSONObject(g.gameCode) ?: JSONObject().put("level", g.difficulty).put("good", 0).put("poor", 0)
        var level = s.optInt("level", 1); var good = s.optInt("good"); var poor = s.optInt("poor")
        when {
            g.accuracy >= 0.8 -> { good++; poor = 0 }
            g.accuracy < 0.5 -> { poor++; good = 0 }
            else -> { good = 0; poor = 0 }
        }
        if (good >= 3 && level < 5) { level++; good = 0 }
        if (poor >= 2 && level > 1) { level--; poor = 0 }
        all.put(g.gameCode, JSONObject().put("level", level).put("good", good).put("poor", poor))
        store.put(patientId, "levels", all.toString())
    }

    // ------------------------------------------------------------ sync
    suspend fun sync(): SyncReport {
        var rejected = 0
        var conflicts = 0
        // push
        while (true) {
            val batch = synchronized(this) { objs("queue").take(BATCH) }
            if (batch.isEmpty()) break
            val body = JSONObject().put("device_uuid", store.deviceUuid).put("platform", "android")
                .put("app_version", BuildConfig.VERSION_NAME).put("operations", JSONArray(batch))
            val res = api.push(body)
            val (r, c, removed) = synchronized(this) { applyResults(batch, res.getJSONArray("results")) }
            rejected += r; conflicts += c
            if (removed == 0 || batch.size < BATCH) break
        }
        // pull
        var since = store.get(patientId, "since")
        var loops = 0
        while (loops++ < 20) {
            val res = api.pull(store.deviceUuid, since)
            val maxSeen = synchronized(this) { merge(res) }
            if (res.optBoolean("truncated") && maxSeen != null) {
                since = maxSeen // page forward by updated_at; server orders by updated_at
                continue
            }
            val next = res.optString("next_since", "")
            if (next.isNotEmpty()) store.put(patientId, "since", next)
            break
        }
        return SyncReport(rejected, conflicts)
    }

    private fun applyResults(batch: List<JSONObject>, results: JSONArray): Triple<Int, Int, Int> {
        val byId = batch.associateBy { it.getString("client_op_id") }
        val removeIds = mutableSetOf<String>()
        val synced = mutableListOf<JSONObject>()
        var rejected = 0
        var conflicts = 0
        for (i in 0 until results.length()) {
            val r = results.getJSONObject(i)
            val op = byId[r.optString("client_op_id")] ?: continue
            val opId = op.getString("client_op_id")
            val type = op.getString("entity_type")
            when (r.optString("status")) {
                "applied", "duplicate" -> { removeIds += opId; synced += op }
                "conflict" -> {
                    removeIds += opId; conflicts++
                    r.optJSONObject("server_state")?.let { if (BUCKET.containsKey(type)) replaceLocal(type, it) }
                }
                "rejected" -> {
                    removeIds += opId; rejected++
                    if (BUCKET.containsKey(type)) setState(type, op.getString("entity_id"), "rejected")
                }
            }
        }
        val queue = objs("queue").filter { it.getString("client_op_id") !in removeIds }
        write("queue", queue)
        for (op in synced) {
            val type = op.getString("entity_type")
            val id = op.getString("entity_id")
            if (BUCKET.containsKey(type) && op.getString("op") == "upsert" &&
                queue.none { it.getString("entity_id") == id }) setState(type, id, "synced")
        }
        return Triple(rejected, conflicts, removeIds.size)
    }

    private fun setState(type: String, id: String, state: String) {
        val name = BUCKET.getValue(type)
        val list = objs(name)
        list.firstOrNull { it.optString("id") == id }?.put("sync_state", state)
        write(name, list)
    }

    private fun replaceLocal(type: String, server: JSONObject) {
        val name = BUCKET.getValue(type)
        val id = server.getString("id")
        val list = objs(name).filter { it.optString("id") != id }.toMutableList()
        if (server.isNull("deleted_at")) list.add(server.put("sync_state", "synced"))
        write(name, list)
    }

    /** Applies a pull response. Returns the newest updated_at seen (used for paging). */
    private fun merge(res: JSONObject): String? {
        val pendingIds = objs("queue").map { it.getString("entity_id") }.toSet()
        var maxSeen: java.time.OffsetDateTime? = null
        for ((type, key) in listOf(REMINDER to "reminders", MEMORY to "memory_records", FAMILY to "family_members")) {
            val arr = res.optJSONArray(key) ?: continue
            val list = objs(key)
            for (i in 0 until arr.length()) {
                val item = arr.getJSONObject(i)
                val id = item.getString("id")
                val upd = Time.parse(item.optString("updated_at"))
                if (maxSeen == null || upd.isAfter(maxSeen)) maxSeen = upd
                if (id in pendingIds) continue // never overwrite a change still waiting to be pushed
                list.removeAll { it.optString("id") == id }
                if (item.isNull("deleted_at")) list.add(item.put("sync_state", "synced"))
            }
            write(key, list)
        }
        res.optJSONArray("caregiver_contacts")?.let { store.put(patientId, "contacts", it.toString()) }
        return maxSeen?.let { Time.toIso(it) }
    }
}
