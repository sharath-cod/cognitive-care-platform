import uuid
from datetime import datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, EmailStr, Field

PIN = Field(pattern=r"^\d{4,6}$", description="4-6 digit PIN")
Purpose = Literal["data_sync", "caregiver_sharing", "location_sharing", "face_recognition", "analytics"]


class CaregiverRegister(BaseModel):
    email: EmailStr
    password: str = Field(min_length=10, max_length=128)
    display_name: str = Field(min_length=1, max_length=120)
    phone: str | None = Field(default=None, max_length=32)
    organisation: str | None = Field(default=None, max_length=120)


class CaregiverLogin(BaseModel):
    email: EmailStr
    password: str = Field(max_length=128)


class PatientLogin(BaseModel):
    patient_id: uuid.UUID
    pin: str = PIN


class TokenOut(BaseModel):
    access_token: str
    token_type: str = "bearer"
    expires_in: int
    role: str
    user_id: uuid.UUID
    patient_id: uuid.UUID | None = None
    caregiver_id: uuid.UUID | None = None


class PatientCreate(BaseModel):
    preferred_name: str = Field(min_length=1, max_length=80)
    birth_year: int | None = Field(default=None, ge=1900, le=2100)
    pin: str = PIN
    primary_language: str = Field(default="en", max_length=10)
    caregiver_sharing_consent: bool
    policy_version: str = Field(min_length=1, max_length=20)


class PatientUpdate(BaseModel):
    preferred_name: str | None = Field(default=None, min_length=1, max_length=80)
    birth_year: int | None = Field(default=None, ge=1900, le=2100)
    primary_language: str | None = Field(default=None, max_length=10)


class PatientOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: uuid.UUID
    preferred_name: str
    birth_year: int | None
    primary_language: str


class PinChange(BaseModel):
    new_pin: str = PIN
    current_pin: str | None = Field(default=None, pattern=r"^\d{4,6}$")


class PairingCodeOut(BaseModel):
    id: uuid.UUID
    code: str
    expires_at: datetime


class RedeemRequest(BaseModel):
    code: str = Field(min_length=6, max_length=20)


class CaregiverLinkOut(BaseModel):
    caregiver_id: uuid.UUID
    display_name: str
    relationship_label: str | None
    is_primary: bool
    phone: str | None = None  # only shown to the patient, never to other caregivers


class ConsentIn(BaseModel):
    purpose: Purpose
    granted: bool
    policy_version: str = Field(min_length=1, max_length=20)


class ConsentOut(BaseModel):
    purpose: str
    granted: bool
    policy_version: str
    recorded_at: datetime


class ConsentState(BaseModel):
    current: list[ConsentOut]
    history: list[ConsentOut]


class AuditOut(BaseModel):
    action: str
    created_at: datetime
    actor_user_id: uuid.UUID | None
    entity_type: str | None
    entity_id: str | None
    request_id: str | None


# ---------------------------------------------------------------- Stage 4
import json  # noqa: E402
import re  # noqa: E402
from datetime import date  # noqa: E402

from pydantic import AwareDatetime, field_validator  # noqa: E402

RRULE_RE = r"^FREQ=(DAILY|WEEKLY|MONTHLY|YEARLY)(;[A-Z]+=[A-Za-z0-9,+\-]+)*$"
_URI_RE = re.compile(r"^(file|content|asset|https)://\S+$|^[\w\-./]+$")


def _check_uri(v: str | None) -> str | None:
    if v is not None and not _URI_RE.match(v):
        raise ValueError("must be a file/content/asset/https URI or a relative path without spaces")
    return v


class GameOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    code: str
    name: str
    description: str | None
    min_difficulty: int
    max_difficulty: int


class ResultIn(BaseModel):
    score: int = Field(ge=0, le=100000)
    accuracy: float = Field(ge=0, le=1)
    avg_response_ms: float | None = Field(default=None, ge=0, le=600000)
    error_count: int = Field(default=0, ge=0, le=100000)
    completed: bool = True
    ended_at: AwareDatetime | None = None
    metrics: dict | None = None

    @field_validator("metrics")
    @classmethod
    def _small(cls, v):
        if v is not None and len(json.dumps(v)) > 8000:
            raise ValueError("metrics too large (max 8 KB)")
        return v


class SessionCreate(BaseModel):
    id: uuid.UUID | None = None
    game_code: str = Field(min_length=1, max_length=40)
    difficulty: int = Field(ge=1, le=10)
    started_at: AwareDatetime
    device_uuid: str | None = Field(default=None, max_length=64)


class ResultOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    score: int
    accuracy: float
    avg_response_ms: float | None
    error_count: int
    completed: bool


class SessionOut(BaseModel):
    id: uuid.UUID
    game_code: str
    difficulty: int
    started_at: datetime
    ended_at: datetime | None
    status: str
    result: ResultOut | None = None


class ReminderIn(BaseModel):
    id: uuid.UUID | None = None
    kind: Literal["medicine", "appointment", "meal", "event", "custom"]
    title: str = Field(min_length=1, max_length=160)
    notes: str | None = Field(default=None, max_length=2000)
    scheduled_at: AwareDatetime
    recurrence_rule: str | None = Field(default=None, max_length=200, pattern=RRULE_RE)
    is_active: bool = True


class ReminderOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: uuid.UUID
    kind: str
    title: str
    notes: str | None
    scheduled_at: datetime
    recurrence_rule: str | None
    is_active: bool
    updated_at: datetime
    deleted_at: datetime | None = None


class MemoryIn(BaseModel):
    id: uuid.UUID | None = None
    title: str = Field(min_length=1, max_length=160)
    description: str | None = Field(default=None, max_length=4000)
    media_uri: str | None = Field(default=None, max_length=500)
    occurred_on: date | None = None

    _uri = field_validator("media_uri")(lambda cls, v: _check_uri(v))


class MemoryOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: uuid.UUID
    title: str
    description: str | None
    media_uri: str | None
    occurred_on: date | None
    updated_at: datetime
    deleted_at: datetime | None = None


class FamilyIn(BaseModel):
    id: uuid.UUID | None = None
    name: str = Field(min_length=1, max_length=120)
    relationship_label: str = Field(min_length=1, max_length=60)
    description: str | None = Field(default=None, max_length=2000)
    photo_uri: str | None = Field(default=None, max_length=500)
    face_consent_id: uuid.UUID | None = None

    _uri = field_validator("photo_uri")(lambda cls, v: _check_uri(v))


class FamilyOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: uuid.UUID
    name: str
    relationship_label: str
    description: str | None
    photo_uri: str | None
    face_consent_id: uuid.UUID | None
    updated_at: datetime
    deleted_at: datetime | None = None


class LanguagePrefIn(BaseModel):
    interface_language: str = Field(max_length=10)
    speech_recognition_language: str | None = Field(default=None, max_length=10)
    tts_language: str | None = Field(default=None, max_length=10)
    font_scale: float = Field(default=1.0, ge=0.8, le=2.5)
    high_contrast: bool = False


class LanguagePrefOut(LanguagePrefIn):
    model_config = ConfigDict(from_attributes=True)
    updated_at: datetime


class NotificationOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: uuid.UUID
    patient_id: uuid.UUID | None
    kind: str
    severity: str
    title: str
    body: str | None
    read_at: datetime | None
    created_at: datetime


class EmergencyIn(BaseModel):
    message: str | None = Field(default=None, max_length=500)
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)


class DeviceOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    device_uuid: str
    platform: str | None
    app_version: str | None
    last_seen_at: datetime | None


class SyncOp(BaseModel):
    client_op_id: str = Field(min_length=1, max_length=64)
    entity_type: Literal["game_session", "reminder", "memory_record", "family_member", "language_preference"]
    op: Literal["upsert", "delete"] = "upsert"
    entity_id: uuid.UUID
    client_modified_at: AwareDatetime | None = None
    data: dict = Field(default_factory=dict)


class SyncPush(BaseModel):
    device_uuid: str = Field(min_length=1, max_length=64)
    platform: str | None = Field(default=None, max_length=20)
    app_version: str | None = Field(default=None, max_length=20)
    operations: list[SyncOp] = Field(max_length=200)


# ---------------------------------------------------------------- Stage 8 (assessments)
class AssessmentRunIn(BaseModel):
    as_of: date | None = None  # default: today (UTC). Past dates are allowed (e.g. to re-run a period)


class ReviewRequestIn(BaseModel):
    note: str | None = Field(default=None, max_length=2000)


class ReviewRecordIn(BaseModel):
    reviewer_name: str = Field(min_length=1, max_length=120)
    note: str = Field(min_length=1, max_length=2000)


class AssessmentOut(BaseModel):
    id: uuid.UUID
    method: str
    created_at: datetime
    period_start: date
    period_end: date
    level: str
    summary: str | None
    indicators: list[dict]
    data_quality: dict
    caveats: list[str]
    thresholds: dict
    is_diagnostic: bool
    disclaimer: str
    clinician_review_status: str
    review_requested_at: datetime | None
    reviewed_at: datetime | None
    reviewed_by_name: str | None
    review_note: str | None


# ---------------------------------------------------------------- Stage 12 (data rights)
class EraseIn(BaseModel):
    confirm_name: str = Field(min_length=1, max_length=80)
