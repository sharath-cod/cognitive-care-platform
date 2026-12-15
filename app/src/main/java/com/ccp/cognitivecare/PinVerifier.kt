package com.ccp.cognitivecare

import android.content.Context
import android.util.Base64
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

enum class PinResult { OK, WRONG, LOCKED, NOT_SET }

/**
 * Offline PIN check, used only when the server cannot be reached.
 * Stores a salted PBKDF2 hash (never the PIN). 5 wrong tries lock it for 15 minutes.
 * This is a convenience lock: a 4-6 digit PIN has a small keyspace.
 */
class PinVerifier(ctx: Context) {
    private val sp = ctx.applicationContext.getSharedPreferences("ccp_pin", Context.MODE_PRIVATE)

    private fun hash(pin: String, salt: ByteArray): ByteArray =
        SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
            .generateSecret(PBEKeySpec(pin.toCharArray(), salt, 120_000, 256)).encoded

    fun set(patientId: String, pin: String) {
        val salt = ByteArray(16).also { SecureRandom().nextBytes(it) }
        sp.edit()
            .putString("$patientId.salt", Base64.encodeToString(salt, Base64.NO_WRAP))
            .putString("$patientId.hash", Base64.encodeToString(hash(pin, salt), Base64.NO_WRAP))
            .putInt("$patientId.fails", 0)
            .putLong("$patientId.locked", 0L)
            .apply()
    }

    fun verify(patientId: String, pin: String): PinResult {
        val now = System.currentTimeMillis()
        if (sp.getLong("$patientId.locked", 0L) > now) return PinResult.LOCKED
        val salt = sp.getString("$patientId.salt", null) ?: return PinResult.NOT_SET
        val stored = sp.getString("$patientId.hash", null) ?: return PinResult.NOT_SET
        val ok = MessageDigest.isEqual(
            Base64.decode(stored, Base64.NO_WRAP),
            hash(pin, Base64.decode(salt, Base64.NO_WRAP)),
        )
        if (ok) {
            sp.edit().putInt("$patientId.fails", 0).apply()
            return PinResult.OK
        }
        val fails = sp.getInt("$patientId.fails", 0) + 1
        val e = sp.edit()
        if (fails >= 5) {
            e.putInt("$patientId.fails", 0).putLong("$patientId.locked", now + 15 * 60_000L)
        } else {
            e.putInt("$patientId.fails", fails)
        }
        e.apply()
        return if (fails >= 5) PinResult.LOCKED else PinResult.WRONG
    }

    fun forget(patientId: String) {
        sp.edit().remove("$patientId.salt").remove("$patientId.hash")
            .remove("$patientId.fails").remove("$patientId.locked").apply()
    }
}
