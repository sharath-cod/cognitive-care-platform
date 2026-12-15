package com.ccp.cognitivecare

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener
import java.io.IOException
import java.util.concurrent.TimeUnit

/** The server answered with an error. */
class ApiException(val status: Int, val code: String, message: String) : Exception(message)

/** No usable connection (offline, DNS, timeout). Never means "the data was invalid". */
class NetworkException(message: String) : Exception(message)

/**
 * Thin client for the FastAPI backend on Render.
 * Timeouts are generous because the free Render plan sleeps and needs ~30-60 s to wake up.
 */
class ApiClient(private val baseUrl: String = Config.API_BASE_URL) {
    @Volatile
    var token: String? = null

    private val http = OkHttpClient.Builder()
        .connectTimeout(45, TimeUnit.SECONDS)
        .readTimeout(60, TimeUnit.SECONDS)
        .callTimeout(90, TimeUnit.SECONDS)
        .build()

    private val jsonType = "application/json; charset=utf-8".toMediaType()

    private suspend fun send(
        method: String,
        path: String,
        body: JSONObject? = null,
        query: Map<String, String> = emptyMap(),
        auth: Boolean = true,
    ): Any? = withContext(Dispatchers.IO) {
        val url = baseUrl.toHttpUrl().newBuilder().apply {
            path.trim('/').split('/').forEach { addPathSegment(it) }
            query.forEach { (k, v) -> addQueryParameter(k, v) }
        }.build()
        val payload = when {
            body != null -> body.toString().toRequestBody(jsonType)
            method == "POST" || method == "PUT" || method == "PATCH" -> "".toRequestBody(jsonType)
            else -> null
        }
        val req = Request.Builder().url(url).method(method, payload).apply {
            header("Accept", "application/json")
            val t = token
            if (auth && t != null) header("Authorization", "Bearer $t")
        }.build()

        try {
            http.newCall(req).execute().use { res ->
                val text = res.body?.string().orEmpty()
                if (res.isSuccessful) {
                    if (text.isBlank()) null else JSONTokener(text).nextValue()
                } else {
                    var code = "http_${res.code}"
                    var message = "Request failed (${res.code})"
                    try {
                        val err = JSONObject(text).getJSONObject("error")
                        code = err.optString("code", code)
                        message = err.optString("message", message)
                    } catch (_: Exception) {
                        // Non-JSON error body (e.g. Render's 503 wake-up page): keep defaults.
                    }
                    if (res.code == 502 || res.code == 503 || res.code == 504) {
                        throw NetworkException("Server is waking up. Please try again in a minute.")
                    }
                    throw ApiException(res.code, code, message)
                }
            }
        } catch (e: IOException) {
            throw NetworkException(e.message ?: "Network error")
        }
    }

    // ---------------------------------------------------------------- auth
    suspend fun caregiverLogin(email: String, password: String): JSONObject {
        val r = send("POST", "/auth/caregivers/login",
            JSONObject().put("email", email).put("password", password), auth = false) as JSONObject
        token = r.getString("access_token")
        return r
    }

    suspend fun registerCaregiver(email: String, password: String, name: String): JSONObject {
        val r = send("POST", "/auth/caregivers/register",
            JSONObject().put("email", email).put("password", password).put("display_name", name),
            auth = false) as JSONObject
        token = r.getString("access_token")
        return r
    }

    suspend fun patientLogin(patientId: String, pin: String): JSONObject =
        send("POST", "/auth/patients/login",
            JSONObject().put("patient_id", patientId).put("pin", pin), auth = false) as JSONObject

    // ---------------------------------------------------------------- patients
    suspend fun listPatients(): List<PatientInfo> {
        val a = send("GET", "/patients") as JSONArray
        return List(a.length()) {
            val o = a.getJSONObject(it)
            PatientInfo(o.getString("id"), o.getString("preferred_name"))
        }
    }

    suspend fun createPatient(name: String, pin: String, consent: Boolean): PatientInfo {
        val o = send("POST", "/patients", JSONObject()
            .put("preferred_name", name)
            .put("pin", pin)
            .put("caregiver_sharing_consent", consent)
            .put("policy_version", Config.POLICY_VERSION)) as JSONObject
        return PatientInfo(o.getString("id"), o.getString("preferred_name"))
    }

    // ---------------------------------------------------------------- safety
    suspend fun emergencyAlert(patientId: String, message: String?, lat: Double?, lon: Double?): JSONObject {
        val b = JSONObject()
        if (message != null) b.put("message", message)
        if (lat != null && lon != null) b.put("latitude", lat).put("longitude", lon)
        return send("POST", "/patients/$patientId/emergency-alerts", b) as JSONObject
    }

    // ---------------------------------------------------------------- sync
    suspend fun push(body: JSONObject): JSONObject = send("POST", "/sync/push", body) as JSONObject

    suspend fun pull(deviceUuid: String, since: String?): JSONObject {
        val q = mutableMapOf("device_uuid" to deviceUuid)
        if (since != null) q["since"] = since
        return send("GET", "/sync/pull", query = q) as JSONObject
    }
}
