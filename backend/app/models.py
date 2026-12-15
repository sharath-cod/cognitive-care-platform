"""SQLAlchemy models. UUID primary keys so offline clients can generate IDs.

Data minimisation: no face embeddings, no raw GPS history, no government IDs.
"""
import uuid
from datetime import date, datetime

from sqlalchemy import (
    JSON, Boolean, CheckConstraint, Date, DateTime, Float, ForeignKey, Index,
    Integer, MetaData, String, Text, UniqueConstraint, Uuid, func,
)
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, relationship

NAMING = {
    "ix": "ix_%(column_0_label)s",
    "uq": "uq_%(table_name)s_%(column_0_name)s",
    "ck": "ck_%(table_name)s_%(constraint_name)s",
    "fk": "fk_%(table_name)s_%(column_0_name)s_%(referred_table_name)s",
    "pk": "pk_%(table_name)s",
}


class Base(DeclarativeBase):
    metadata = MetaData(naming_convention=NAMING)


def _id():
    return mapped_column(Uuid, primary_key=True, default=uuid.uuid4)


def _fk(target: str, nullable=False, ondelete="CASCADE", **kw):
    return mapped_column(Uuid, ForeignKey(target, ondelete=ondelete), nullable=nullable, **kw)


class Timestamps:
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False)
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now(), nullable=False)


class User(Timestamps, Base):
    __tablename__ = "users"
    __table_args__ = (
        CheckConstraint("role IN ('patient','caregiver','admin')", name="role_valid"),
        CheckConstraint("role = 'patient' OR email IS NOT NULL", name="non_patient_has_email"),
    )
    id: Mapped[uuid.UUID] = _id()
    role: Mapped[str] = mapped_column(String(20), nullable=False)
    display_name: Mapped[str] = mapped_column(String(120), nullable=False)
    email: Mapped[str | None] = mapped_column(String(254), unique=True)
    password_hash: Mapped[str | None] = mapped_column(String(255))
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    last_login_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class Patient(Timestamps, Base):
    __tablename__ = "patients"
    __table_args__ = (
        CheckConstraint("failed_pin_attempts >= 0", name="attempts_nonneg"),
        CheckConstraint("birth_year IS NULL OR birth_year BETWEEN 1900 AND 2100", name="birth_year_range"),
    )
    id: Mapped[uuid.UUID] = _id()
    user_id: Mapped[uuid.UUID] = _fk("users.id", unique=True)
    preferred_name: Mapped[str] = mapped_column(String(80), nullable=False)
    birth_year: Mapped[int | None] = mapped_column(Integer)  # year only: minimisation
    pin_hash: Mapped[str | None] = mapped_column(String(255))
    failed_pin_attempts: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    locked_until: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    primary_language: Mapped[str] = mapped_column(String(10), default="en", nullable=False)


class Caregiver(Timestamps, Base):
    __tablename__ = "caregivers"
    id: Mapped[uuid.UUID] = _id()
    user_id: Mapped[uuid.UUID] = _fk("users.id", unique=True)
    phone: Mapped[str | None] = mapped_column(String(32))
    organisation: Mapped[str | None] = mapped_column(String(120))


class PatientCaregiverLink(Timestamps, Base):
    __tablename__ = "patient_caregiver_links"
    __table_args__ = (
        UniqueConstraint("patient_id", "caregiver_id", name="uq_patient_caregiver"),
        CheckConstraint("status IN ('active','revoked')", name="status_valid"),
        Index("ix_pcl_caregiver", "caregiver_id"),
    )
    id: Mapped[uuid.UUID] = _id()
    patient_id: Mapped[uuid.UUID] = _fk("patients.id")
    caregiver_id: Mapped[uuid.UUID] = _fk("caregivers.id")
    relationship_label: Mapped[str | None] = mapped_column(String(60))
    is_primary: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    status: Mapped[str] = mapped_column(String(10), default="active", nullable=False)
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class PairingCode(Timestamps, Base):
    __tablename__ = "pairing_codes"
    __table_args__ = (
        CheckConstraint("expires_at > created_at", name="expiry_after_creation"),
        Index("ix_pairing_patient", "patient_id"),
    )
    id: Mapped[uuid.UUID] = _id()
    patient_id: Mapped[uuid.UUID] = _fk("patients.id")
    code_hash: Mapped[str] = mapped_column(String(128), unique=True, nullable=False)  # never store raw code
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    redeemed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    redeemed_by_caregiver_id: Mapped[uuid.UUID | None] = _fk(
        "caregivers.id", nullable=True, ondelete="SET NULL")
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class ConsentRecord(Timestamps, Base):
    """Append-only: withdrawing consent adds a new row with granted=False."""
    __tablename__ = "consent_records"
    __table_args__ = (
        CheckConstraint(
            "purpose IN ('data_sync','caregiver_sharing','location_sharing','face_recognition','analytics')",
            name="purpose_valid"),
        Index("ix_consent_patient_purpose", "patient_id", "purpose", "created_at"),
    )
    id: Mapped[uuid.UUID] = _id()
    patient_id: Mapped[uuid.UUID] = _fk("patients.id")
    purpose: Mapped[str] = mapped_column(String(40), nullable=False)
    granted: Mapped[bool] = mapped_column(Boolean, nullable=False)
    policy_version: Mapped[str] = mapped_column(String(20), nullable=False)
    recorded_by_user_id: Mapped[uuid.UUID | None] = _fk("users.id", nullable=True, ondelete="SET NULL")


class GameCatalogue(Timestamps, Base):
    __tablename__ = "game_catalogue"
    __table_args__ = (
        CheckConstraint("min_difficulty >= 1 AND max_difficulty >= min_difficulty", name="difficulty_range"),
    )
    id: Mapped[uuid.UUID] = _id()
    code: Mapped[str] = mapped_column(String(40), unique=True, nullable=False)
    name: Mapped[str] = mapped_column(String(80), nullable=False)
    description: Mapped[str | None] = mapped_column(Text)
    min_difficulty: Mapped[int] = mapped_column(Integer, default=1, nullable=False)
    max_difficulty: Mapped[int] = mapped_column(Integer, default=5, nullable=False)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)


class Device(Timestamps, Base):
    __tablename__ = "devices"
    id: Mapped[uuid.UUID] = _id()
    patient_id: Mapped[uuid.UUID] = _fk("patients.id")
    device_uuid: Mapped[str] = mapped_column(String(64), unique=True, nullable=False)
    platform: Mapped[str | None] = mapped_column(String(20))
    app_version: Mapped[str | None] = mapped_column(String(20))
    last_seen_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class GameSession(Timestamps, Base):
    __tablename__ = "game_sessions"
    __table_args__ = (
        CheckConstraint("status IN ('in_progress','completed','abandoned')", name="status_valid"),
        CheckConstraint("difficulty >= 1", name="difficulty_pos"),
        CheckConstraint("ended_at IS NULL OR ended_at >= started_at", name="end_after_start"),
        Index("ix_sessions_patient_started", "patient_id", "started_at"),
    )
    id: Mapped[uuid.UUID] = _id()  # may be client generated
    patient_id: Mapped[uuid.UUID] = _fk("patients.id")
    game_id: Mapped[uuid.UUID] = _fk("game_catalogue.id", ondelete="RESTRICT")
    device_id: Mapped[uuid.UUID | None] = _fk("devices.id", nullable=True, ondelete="SET NULL")
    difficulty: Mapped[int] = mapped_column(Integer, nullable=False)
    started_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    ended_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    status: Mapped[str] = mapped_column(String(15), default="in_progress", nullable=False)


class GameResult(Timestamps, Base):
    __tablename__ = "game_results"
    __table_args__ = (
        CheckConstraint("score >= 0", name="score_nonneg"),
        CheckConstraint("accuracy >= 0 AND accuracy <= 1", name="accuracy_range"),
        CheckConstraint("avg_response_ms IS NULL OR avg_response_ms >= 0", name="response_nonneg"),
        CheckConstraint("error_count >= 0", name="errors_nonneg"),
        Index("ix_results_patient", "patient_id", "created_at"),
    )
    id: Mapped[uuid.UUID] = _id()
    session_id: Mapped[uuid.UUID] = _fk("game_sessions.id", unique=True)
    patient_id: Mapped[uuid.UUID] = _fk("patients.id")
    score: Mapped[int] = mapped_column(Integer, nullable=False)
    accuracy: Mapped[float] = mapped_column(Float, nullable=False)
    avg_response_ms: Mapped[float | None] = mapped_column(Float)
    error_count: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    completed: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    metrics: Mapped[dict | None] = mapped_column(JSON)


class MemoryRecord(Timestamps, Base):
    __tablename__ = "memory_records"
    __table_args__ = (Index("ix_memory_patient", "patient_id"),)
    id: Mapped[uuid.UUID] = _id()
    patient_id: Mapped[uuid.UUID] = _fk("patients.id")
    title: Mapped[str] = mapped_column(String(160), nullable=False)
    description: Mapped[str | None] = mapped_column(Text)
    media_uri: Mapped[str | None] = mapped_column(String(500))
    occurred_on: Mapped[date | None] = mapped_column(Date)
    created_by_user_id: Mapped[uuid.UUID | None] = _fk("users.id", nullable=True, ondelete="SET NULL")
    deleted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))  # tombstone for sync



class FamilyMember(Timestamps, Base):
    __tablename__ = "family_members"
    __table_args__ = (Index("ix_family_patient", "patient_id"),)
    id: Mapped[uuid.UUID] = _id()
    patient_id: Mapped[uuid.UUID] = _fk("patients.id")
    name: Mapped[str] = mapped_column(String(120), nullable=False)
    relationship_label: Mapped[str] = mapped_column(String(60), nullable=False)
    description: Mapped[str | None] = mapped_column(Text)
    photo_uri: Mapped[str | None] = mapped_column(String(500))
    # Face enrolment is only allowed with a face_recognition consent record.
    face_consent_id: Mapped[uuid.UUID | None] = _fk(
        "consent_records.id", nullable=True, ondelete="SET NULL")
    deleted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))  # tombstone for sync



class Reminder(Timestamps, Base):
    __tablename__ = "reminders"
    __table_args__ = (
        CheckConstraint("kind IN ('medicine','appointment','meal','event','custom')", name="kind_valid"),
        Index("ix_reminders_patient_time", "patient_id", "scheduled_at"),
    )
    id: Mapped[uuid.UUID] = _id()
    patient_id: Mapped[uuid.UUID] = _fk("patients.id")
    kind: Mapped[str] = mapped_column(String(20), nullable=False)
    title: Mapped[str] = mapped_column(String(160), nullable=False)
    notes: Mapped[str | None] = mapped_column(Text)
    scheduled_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    recurrence_rule: Mapped[str | None] = mapped_column(String(200))  # RFC 5545 RRULE
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    created_by_user_id: Mapped[uuid.UUID | None] = _fk("users.id", nullable=True, ondelete="SET NULL")
    deleted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))  # tombstone for sync



class Notification(Timestamps, Base):
    __tablename__ = "notifications"
    __table_args__ = (
        CheckConstraint("severity IN ('info','warning','emergency')", name="severity_valid"),
        Index("ix_notif_recipient_read", "recipient_user_id", "read_at"),
    )
    id: Mapped[uuid.UUID] = _id()
    recipient_user_id: Mapped[uuid.UUID] = _fk("users.id")
    patient_id: Mapped[uuid.UUID | None] = _fk("patients.id", nullable=True)
    kind: Mapped[str] = mapped_column(String(40), nullable=False)
    severity: Mapped[str] = mapped_column(String(10), default="info", nullable=False)
    title: Mapped[str] = mapped_column(String(160), nullable=False)
    body: Mapped[str | None] = mapped_column(Text)
    read_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class CognitiveAssessment(Timestamps, Base):
    """Non-diagnostic activity summary. is_diagnostic is locked to false."""
    __tablename__ = "cognitive_assessments"
    __table_args__ = (
        CheckConstraint("is_diagnostic = FALSE", name="never_diagnostic"),
        CheckConstraint("period_end >= period_start", name="period_valid"),
        CheckConstraint(
            "clinician_review_status IN ('not_requested','pending','reviewed')", name="review_valid"),
        Index("ix_assess_patient_period", "patient_id", "period_end"),
    )
    id: Mapped[uuid.UUID] = _id()
    patient_id: Mapped[uuid.UUID] = _fk("patients.id")
    period_start: Mapped[date] = mapped_column(Date, nullable=False)
    period_end: Mapped[date] = mapped_column(Date, nullable=False)
    method: Mapped[str] = mapped_column(String(40), nullable=False)  # e.g. 'baseline_v1'
    indicators: Mapped[dict] = mapped_column(JSON, nullable=False)
    summary: Mapped[str | None] = mapped_column(Text)
    is_diagnostic: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    clinician_review_status: Mapped[str] = mapped_column(String(15), default="not_requested", nullable=False)
    review_requested_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    reviewed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    reviewed_by_name: Mapped[str | None] = mapped_column(String(120))  # self-reported, NOT verified
    review_note: Mapped[str | None] = mapped_column(Text)


class ProgressHistory(Timestamps, Base):
    __tablename__ = "progress_history"
    __table_args__ = (
        UniqueConstraint("patient_id", "game_id", "period_date", name="uq_progress_day"),
        CheckConstraint("sessions_count >= 0", name="count_nonneg"),
    )
    id: Mapped[uuid.UUID] = _id()
    patient_id: Mapped[uuid.UUID] = _fk("patients.id")
    game_id: Mapped[uuid.UUID] = _fk("game_catalogue.id", ondelete="RESTRICT")
    period_date: Mapped[date] = mapped_column(Date, nullable=False)
    sessions_count: Mapped[int] = mapped_column(Integer, nullable=False)
    avg_score: Mapped[float | None] = mapped_column(Float)
    avg_accuracy: Mapped[float | None] = mapped_column(Float)
    avg_response_ms: Mapped[float | None] = mapped_column(Float)


class LanguagePreference(Timestamps, Base):
    """Interface language, STT and TTS are tracked separately on purpose."""
    __tablename__ = "language_preferences"
    __table_args__ = (CheckConstraint("font_scale >= 0.8 AND font_scale <= 2.5", name="font_scale_range"),)
    id: Mapped[uuid.UUID] = _id()
    patient_id: Mapped[uuid.UUID] = _fk("patients.id", unique=True)
    interface_language: Mapped[str] = mapped_column(String(10), default="en", nullable=False)
    speech_recognition_language: Mapped[str | None] = mapped_column(String(10))
    tts_language: Mapped[str | None] = mapped_column(String(10))
    font_scale: Mapped[float] = mapped_column(Float, default=1.0, nullable=False)
    high_contrast: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)


class SyncRecord(Timestamps, Base):
    __tablename__ = "sync_records"
    __table_args__ = (
        UniqueConstraint("device_id", "client_op_id", name="uq_sync_device_op"),  # duplicate prevention
        CheckConstraint("status IN ('applied','duplicate','conflict','rejected')", name="status_valid"),
        Index("ix_sync_patient", "patient_id", "created_at"),
    )
    id: Mapped[uuid.UUID] = _id()
    patient_id: Mapped[uuid.UUID] = _fk("patients.id")
    device_id: Mapped[uuid.UUID] = _fk("devices.id")
    client_op_id: Mapped[str] = mapped_column(String(64), nullable=False)
    entity_type: Mapped[str] = mapped_column(String(40), nullable=False)
    entity_id: Mapped[uuid.UUID] = mapped_column(Uuid, nullable=False)
    status: Mapped[str] = mapped_column(String(10), nullable=False)
    payload_hash: Mapped[str | None] = mapped_column(String(64))


class AuditLog(Base):
    """Append-only. actor kept as SET NULL so history survives user deletion."""
    __tablename__ = "audit_logs"
    __table_args__ = (
        Index("ix_audit_patient_time", "patient_id", "created_at"),
        Index("ix_audit_actor_time", "actor_user_id", "created_at"),
    )
    id: Mapped[uuid.UUID] = _id()
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), nullable=False)
    actor_user_id: Mapped[uuid.UUID | None] = _fk("users.id", nullable=True, ondelete="SET NULL")
    patient_id: Mapped[uuid.UUID | None] = _fk("patients.id", nullable=True, ondelete="SET NULL")
    action: Mapped[str] = mapped_column(String(60), nullable=False)
    entity_type: Mapped[str | None] = mapped_column(String(40))
    entity_id: Mapped[str | None] = mapped_column(String(64))
    request_id: Mapped[str | None] = mapped_column(String(64))
    details: Mapped[dict | None] = mapped_column(JSON)
