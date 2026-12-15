package com.ccp.cognitivecare

import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.time.temporal.ChronoUnit

object Time {
    // ISO_OFFSET_DATE_TIME always writes seconds, which the API's AwareDatetime parser likes.
    private val iso = DateTimeFormatter.ISO_OFFSET_DATE_TIME

    fun nowIso(): String = OffsetDateTime.now().truncatedTo(ChronoUnit.SECONDS).format(iso)

    fun toIso(t: OffsetDateTime): String = t.truncatedTo(ChronoUnit.SECONDS).format(iso)

    /** The server may return times with or without an offset (SQLite vs PostgreSQL). Treat no offset as UTC. */
    fun parse(s: String): OffsetDateTime = try {
        OffsetDateTime.parse(s)
    } catch (e: DateTimeParseException) {
        try {
            LocalDateTime.parse(s).atOffset(ZoneOffset.UTC)
        } catch (e2: DateTimeParseException) {
            OffsetDateTime.now()
        }
    }
}
