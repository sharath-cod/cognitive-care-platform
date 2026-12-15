# Privacy and ethics

> **Not legal advice.** This is a developer's review. The Digital Personal Data Protection Act, 2023 and its Rules need
> review by a qualified lawyer (including which Rules are in force and from when) before any real use. Encryption and access
> control alone do **not** make a system compliant: the Act is mostly about notice, consent, purpose, rights and accountability.

## 1. Purpose and limits
The system helps a person with memory problems keep routines and lets caregivers help. It processes health-related information
about a vulnerable person, so it is treated as sensitive even though the Act has no separate "sensitive" class.
It is **not** a diagnostic tool, a medical device or an emergency service. It must not be used for insurance, employment,
legal capacity or care-allocation decisions.

## 2. What data exists and where
| Data | Where | Why | Who can see it | Removal |
|---|---|---|---|---|
| Caregiver name, email, phone, password hash | server | accounts; phone shown to the patient | the caregiver; patient sees name and phone of their caregivers | erase flow does not delete caregiver accounts (no caregiver deletion yet) |
| Patient name, birth year, language, PIN hash | server + phone | identification, personalisation | patient and linked caregivers | patient erase |
| Game results (scores, accuracy, response times, level) | server + phone | progress, adaptation | patient and linked caregivers | patient erase |
| Reminders (titles and notes may name medicines) | server + phone | reminders | patient, linked caregivers | patient erase; **titles appear on the phone lock screen** |
| Family names, relationships, descriptions, memory text | server + phone | memory support | patient, linked caregivers | patient erase |
| Photos | phone only (not uploaded) | memory support | anyone with the unlocked phone | uninstall / clear app data |
| Consent records (append-only) | server | proof of choices | patient, linked caregivers | patient erase (see 4) |
| Emergency alerts (message; coordinates in the text only if location consent) | server (as notifications) | alert caregivers | linked caregivers | patient erase |
| Activity assessments, review notes, reviewer names | server | caregiver/clinician summary | linked caregivers | patient erase |
| Devices (id, platform, version), sync records (ids, hashes) | server | sync | linked caregivers see devices | patient erase |
| Audit log (action, time, actor id, request id) | server | accountability | linked caregivers see a patient's entries | kept after erase without a link to the patient |
| Language/display preferences | server + phone | accessibility | patient, caregivers | patient erase |
| Voice | handled by Android speech services if the experimental voice is on; **not stored by this app** | voice commands | the speech provider may receive audio | switch voice off; check the provider's terms |
| Server logs | server | operations | operators | rotate; contain request paths and ids, not bodies |
Not collected: government ID numbers, date of birth, continuous location, contact lists, face embeddings, microphone recordings.

## 3. Consent model in the product
Purposes: `caregiver_sharing`, `location_sharing`, `face_recognition`, `data_sync`, `analytics`. Consent is append-only (withdrawal is a new
record), versioned by `policy_version`, enforced by the server (not only the screens), and audited.
- Caregivers get no access without the patient's current sharing consent; withdrawing it ends access at once and only the patient can restore it.
- Location in an emergency alert needs `location_sharing`; the assessment needs `analytics`; face recognition (not built) would need `face_recognition`.
- Pressing the emergency button is treated as the patient's own act of sharing, so alerts go to linked caregivers even without sharing consent (a "vital interests" style choice that a lawyer must confirm).
- **A caregiver creates the patient profile and records the first consent on the patient's behalf.** That is a weak point: see 5.

## 4. DPDP Act 2023: obligations and status
Status: **Done** = implemented and tested; **Partly** = some technical support; **Not done**; **Legal** = needs a lawyer's decision.
| Obligation (Act section, summarised) | Status | What exists / what is missing |
|---|---|---|
| Lawful purpose and valid consent: free, specific, informed, unconditional, unambiguous; clear affirmative action (s.4, s.6) | Partly, Legal | per-purpose consent records and tick-box at profile creation; no full informed consent text, no consent shown in the patient's language, consent can be recorded by a caregiver |
| Notice before or with the consent request: what data, why, how to exercise rights, how to complain, in English or a listed Indian language (s.5) | Not done | no privacy notice or policy text exists; the in-app text is a short summary only |
| Withdraw consent as easily as giving it; stop processing after withdrawal (s.6) | Partly | patient can withdraw in the app (needs internet) and a caregiver can record it; sharing stops at once; other purposes are enforced where used; no automatic deletion after withdrawal |
| Verifiable consent of a lawful guardian for a person with a disability who has one (s.9) | Not done, Legal | capacity and guardianship are not modelled; many patients may not be able to give valid consent themselves |
| Purpose limitation and minimisation | Done (design) | birth year only, no location history, no embeddings, no IDs, assessment only with consent; no secondary use; no data used to train models |
| Accuracy and completeness of data used for decisions affecting the person (s.8) | Partly | caregivers can correct profile and content; assessment is descriptive and caveated |
| Reasonable security safeguards (s.8) | Partly | scrypt-hashed PIN/passwords with a secret pepper, lockouts, throttling, authorisation checks, audit log, TLS-ready proxy, security headers; **not done:** encryption of the phone's local database, encryption at rest in the app, independent security review, token revocation, backups policy |
| Notify the Data Protection Board and affected people of a breach (s.8) | Not done | no breach detection or procedure |
| Erase data when the purpose is served or consent is withdrawn; retention limits (s.8) | Partly | `POST /patients/{id}/erase` (patient or main caregiver) with cascade deletion, tested; **no retention schedule, no automatic purge, backups not covered, phone data must be removed on the phone** |
| Right to information about data and processing (s.11) | Done | `GET /patients/{id}/export`; downloadable from the dashboard |
| Right to correction and erasure (s.12) | Partly | profile and content editable; erase endpoint; no formal request workflow |
| Grievance redressal contact and timelines (s.8, s.13) | Not done | no grievance officer, contact point or process in the product |
| Right to nominate someone to act in case of death or incapacity (s.14) | Not done, Legal | not modelled (the "main caregiver" is not a legal nominee) |
| Children's data and tracking (s.9) | Not applicable (intended users are adults) | no age check; if minors could use it, verifiable parental consent is needed |
| Cross-border transfer (s.16) | Legal | depends on hosting; host in India unless advised otherwise |
| Significant Data Fiduciary duties (impact assessment, audits, DPO) (s.10) | Legal | depends on volume and sensitivity as notified; an impact assessment is advisable for health data |
| Data processors/contracts (hosting, speech vendors) | Not done | speech services and hosting providers need agreements and disclosure |
| Registration/other duties under the Rules | Legal | check the current Rules and commencement dates |

## 5. Risks and mitigations
| Risk | Mitigation built in | Still needed |
|---|---|---|
| Invalid consent from a person who lacks capacity | none beyond the tick box | guardian/representative model, assessment of capacity by a professional, local-language consent process |
| Caregiver misuse or control (reading everything, withholding the patient's choices) | audit log shows access; patient can withdraw sharing; caregiver actions are attributed | a way for the patient or a trusted third party to raise concerns; safeguarding policy |
| Data leak of a short PIN | scrypt + pepper + lockout; pepper kept outside the database | a stronger second factor for caregivers, security review |
| Lock-screen exposure of reminder text | none | option for neutral notification text |
| Voice audio leaving the device | voice is off by default and labelled experimental | prefer offline recognisers; disclose the provider |
| Location exposure | one reading, only with consent, only at an alert; coordinates are stored in the alert text on the server | shorter retention for alerts; consider not storing coordinates |
| Misreading the assessment as a diagnosis | wording, disclaimers, caveats, persistence rule, caregiver-only, consent needed, tests on wording | training for caregivers; clinical oversight |
| Unequal performance across language, literacy, vision, hearing, motor ability, culture | levels adapt; extra time; large controls; English/Hindi | no fairness analysis; word lists and pictures unreviewed; regional languages missing |
| False reassurance from alerts or "safety" features | alert wording; no claim to prevent wandering; 112 shown | real-world testing; SMS/push delivery; do not market as safety equipment |
| Backups resurrect erased data | none | restore procedure that re-applies erasures |

## 6. Ethics
- **Dignity and autonomy.** Use the least intrusive support; involve the person; allow them to withdraw sharing even when caregivers disagree. There is a real tension between autonomy and safety; the product chooses the patient's control and says so.
- **Honesty about uncertainty.** The assessment states what it compared and what it cannot know; no accuracy is claimed; the only numbers (about 2-3% false flags, 66-90% detection) come from invented players and mean nothing clinically.
- **Human oversight.** Results go to caregivers, not to the patient; clinician review is supported; a clinician's name is not verified.
- **No hidden use of data.** Not sold, not used to train models, not shared with third parties by the application.
- **Equity.** North East India has many languages; only English and Hindi (partly) exist; speech support is untested; do not deploy as if it served everyone.
- **Do no harm.** Features that could cause harm if wrong (face recognition, wandering detection, diagnosis) are deliberately absent or inert.

## 7. Before any pilot with real people
1. Ethics committee or institutional review; involve clinicians and patient/caregiver representatives.
2. A lawyer's review of the DPDP position, consent, guardianship, and the privacy notice in the languages used.
3. A data protection impact assessment, a security review, and a breach and grievance procedure with named owners.
4. Encrypt the phone database; HTTPS everywhere; hosting in India; backups with an erasure-aware restore.
5. Test the app on real devices with real users (including people with low vision and hearing loss), and test every language you claim.
6. Review Hindi and any other text with native speakers; review game content for cultural fit.
7. Decide retention periods and implement the purge.
8. Written statement to participants that the tool does not diagnose and is not an emergency service.
