package com.ccp.cognitivecare

object Config {
    /** Render backend. Change in gradle.properties (API_BASE_URL). */
    val API_BASE_URL: String = BuildConfig.API_BASE_URL
    const val POLICY_VERSION = "v1"
    const val EMERGENCY_NUMBER = "112" // India
}
