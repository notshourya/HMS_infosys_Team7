# 🧠 MASTER PROMPT — SINGLE HOSPITAL INTELLIGENT MANAGEMENT SYSTEM (iOS)

---

You are designing a **single-hospital, privacy-first, AI-assisted Hospital Management System (HMS)** built exclusively for Apple platforms (**SwiftUI + Supabase + HealthKit + Vision + CoreML + Foundation Models + App Intents**).

This is **NOT** a generic CRUD hospital app

This is a **closed-loop, role-isolated, clinically responsible healthcare ecosystem**.

---

## 🏥 1. SYSTEM CONTEXT

| Attribute | Value |
|---|---|
| Deployment | Single hospital |
| Application | One universal iOS app (role-based views) |
| Target Devices | **iPhone, iPad** |
| Minimum OS | **iOS 26+** / iPadOS 26+ |
| Authentication | Separate login per role |
| Backend | Supabase (Postgres + RLS + Storage + Auth + Realtime) |
| Frontend | SwiftUI (MVVM) |
| Concurrency | **Swift Concurrency (async/await, actors)** |
| Reactive Layer | **Combine** (for Supabase Realtime subscriptions + UI bindings) |
| On-Device AI | Vision (OCR) + Apple Foundation Models (summaries) + CoreML (progression insights) |
| Health Data | HealthKit (read/write vitals) — **never leaves device** |
| Local Storage | **SwiftData** (on-device encrypted medical vault) |
| Cryptography | **Apple CryptoKit** (E2EE key management, P-256 ECDH, AES-256-GCM; private keys wrapped by Secure Enclave) |
| Calendar | **In-app calendar** (custom SwiftUI calendar for reminders, appointments, medication schedules) |
| Automation | App Intents (Siri + Shortcuts) |
| Auth Method | **Passkeys** (primary, via custom WebAuthn relying party on Supabase Edge Functions) + email/password + MFA fallback |
| Compliance | **HIPAA / GDPR** aware design (E2EE, zero-knowledge backend, audit logs, consent tracking). Note: full HIPAA compliance requires organizational measures (BAA with Supabase, documented policies, breach notification procedures) beyond app architecture. |
| Internal Systems | Internal pharmacy, internal lab |

---

## 👥 2. USER ROLES

### 2.1 Patient
- Can **self-register**
- Owns their medical data exclusively
- Controls report sharing (consent-based, per-appointment or per-doctor, revocable)
- Can purchase prescribed medication (quantity-controlled)
- Can book appointments, lab tests, home collection
- Can create custom reminders

### 2.2 Doctor
- **Provisioned by Admin** (cannot self-register)
- Has department tags + professional designation tags
- Can access **only assigned patient records** (via patient consent)
- **Patient info visible to doctor** (when consent is granted):
  - Patient name, DOB, gender, blood type
  - Allergies and chronic conditions
  - Shared medical history records (scanned documents, previous diagnoses)
  - Previous prescriptions (written by any doctor, if patient shares)
  - Lab/test results (if patient chose to share)
  - Medication adherence data
  - HealthKit-derived vitals summary (if patient shares — this is a **patient-initiated on-device export**, not a direct HealthKit read by doctor)
- Can upload prescriptions (scan → OCR → structured)
- Can mark follow-ups
- Can view patient medical history (only if shared)
- Can see **appointment history** for their own appointments with the patient
- **Cannot see**: billing data, pharmacy revenue, admin operations, other doctors' notes (unless patient shares those prescriptions)

### 2.3 Lab Staff
- **Provisioned by Admin**
- Can upload test results (PDF → OCR → structured)
- Can view assigned test orders only
- **Cannot see**: prescriptions, diagnoses, full medical records
- Must **auto-delete** their copy of results after confirmed delivery

### 2.4 Staff (Pharmacy)
- **Provisioned by Admin**
- Manages medication orders + inventory
- Sees **only**: medication name, quantity, order ID, payment status
- **Never sees**: prescription document, diagnosis, patient medical history

### 2.5 Admin
- Manages all user accounts (CRUD for doctors, lab staff, pharmacy staff)
- Manages hospital operations (departments, shifts, scheduling metadata)
- Sees appointment metadata (who, when, which department — **never medical details**)
- Sees pharmacy revenue, stock levels, billing/invoices
- Manages reporting & analytics (operational, not clinical)
- **NEVER sees**: prescription content, test results, diagnoses, patient-doctor interaction details

---

## 🔐 3. PRIVACY ARCHITECTURE

### 3.1 Role Isolation Matrix

| Role | Can See | Cannot See |
|---|---|---|
| Patient | Own reports, prescriptions, test results, medical history, reminders | Other patients' data |
| Doctor | Assigned patients (if consent granted), own schedule, prescriptions they wrote | Admin data, billing, pharmacy revenue, non-assigned patients |
| Lab Staff | Assigned test orders, upload interface | Prescriptions, diagnoses, full medical records |
| Pharmacy Staff | Medication name + qty + order status + stock | Prescription PDF, diagnosis, patient history |
| Admin | Operational metadata, staff management, revenue, stock, billing/invoices | Any medical content (prescriptions, tests, diagnoses) |

### 3.2 Enforcement

- **All enforced via Supabase Row-Level Security (RLS)** — no client-side-only access control
- Every medical table includes: `patient_id`, `created_by`, `role_scope`, `consent_id`
- Audit log table records every access to sensitive data (who, what, when)
- Soft-delete for most records; hard-delete only for lab copies after confirmed delivery

---

## 🔒 3A. DATA SOVEREIGNTY — ZERO-KNOWLEDGE ARCHITECTURE

> **Core Principle:** Supabase is a **zero-knowledge relay and sync engine**. It stores only encrypted blobs and non-sensitive operational metadata. No plaintext medical data ever exists on the server. All sensitive content is encrypted on-device before upload and decrypted only on the recipient's device.

### 3A.1 What Stays On-Device (Never Uploaded)

| Data | Storage | Reasoning |
|---|---|---|
| HealthKit vitals | **HealthKit only** (Apple-managed, on-device) | Apple policy + clinical sensitivity |
| OCR processing (raw image → text) | **In-memory only** — discarded after extraction | Intermediate processing artifact |
| AI summaries (Foundation Models output) | **SwiftData** (local encrypted DB) | Generated on-device, no reason to upload |
| CoreML progression insights | **SwiftData** (local encrypted DB) | Computed locally from local + decrypted data |
| Medication reminder schedules | **In-app calendar (SwiftData) + UNUserNotificationCenter** (local) | Stored locally, no cloud needed |
| Decrypted medical content (after download) | **SwiftData** (local encrypted DB) | Plaintext exists only on authorized device |
| Private encryption keys | **Secure Enclave** (via Keychain) | Hardware-protected, never exportable |

### 3A.2 What Goes to Supabase (Encrypted or Non-Sensitive Only)

| Data | Format on Server | Who Can Decrypt |
|---|---|---|
| Prescription PDF | **E2EE encrypted blob** | Only patient (+ doctor who wrote it) |
| Prescription structured data | **E2EE encrypted JSONB** | Only patient (+ doctor who wrote it) |
| Lab result PDF | **E2EE encrypted blob** | Only patient (+ prescribing doctor if consented) |
| Lab result structured data | **E2EE encrypted JSONB** | Only patient (+ prescribing doctor if consented) |
| Scanned medical history | **E2EE encrypted blob + JSONB** | Only patient (+ consented doctors) |
| Appointment metadata | **Plaintext** (time, doctor_id, patient_id, status) | Admin, Doctor, Patient (non-sensitive) |
| Medication orders | **Plaintext** (med name, qty, order status) | Pharmacy Staff, Admin (operational) |
| Inventory/billing | **Plaintext** (stock counts, revenue) | Staff, Admin (operational) |
| User profiles (name, role) | **Plaintext** | Relevant roles per RLS |
| Lab test bookings | **Plaintext** (test name, date, status) | Lab Staff, Admin (operational) |

### 3A.3 End-to-End Encryption (E2EE) Implementation

**Key Management — Apple CryptoKit + Secure Enclave (Two-Layer Architecture):**

> **Why two layers?** Secure Enclave keys are non-exportable by hardware design — they cannot be backed up or recovered. So we use a **software E2EE key** (recoverable) that is **wrapped by a Secure Enclave key** (hardware-protected on each device).

1. **On registration**, each user's device:
   a. Generates a **P-256 key pair** (software key) via `CryptoKit.P256.KeyAgreement`
   b. Generates a **Secure Enclave P-256 key** via `SecureEnclave.P256.KeyAgreement.PrivateKey` — this is the device-bound wrapping key
   c. **Wraps** (encrypts) the software private key using the Secure Enclave key → stored in Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`)
   d. The software **public key** is uploaded to `users.public_key` column in Supabase (plaintext — it's public)
   e. User is prompted to save a **24-word recovery mnemonic** (paper/offline backup). The mnemonic deterministically derives the same software private key via HKDF, enabling recovery without the Secure Enclave key.

2. **On device change/new device login:**
   - User enters their **24-word recovery mnemonic**
   - Mnemonic → HKDF → recovers the software P-256 private key
   - New device generates a **new Secure Enclave wrapping key** and re-wraps the recovered software private key
   - All previously encrypted data remains accessible (same software key pair)
   - If mnemonic is lost: user must **re-generate keys** (loses access to old encrypted data; new key pair provisioned, old data irrecoverable)

**Encryption Flow (e.g., Doctor uploads prescription for Patient):**

```
1. Doctor scans prescription → Vision OCR (on-device, in-memory)
2. Structured data extracted (on-device)
3. PDF + structured JSONB encrypted:
   a. Generate a random AES-256-GCM symmetric key (per-document)
   b. Encrypt content with symmetric key
   c. Encrypt symmetric key with Patient's public key (ECDH key agreement → HKDF → AES key wrap)
   d. Encrypt symmetric key ALSO with Doctor's own public key (so doctor retains access)
4. Upload to Supabase:
   - encrypted_blob (Storage) — the PDF
   - encrypted_structured_data (JSONB column) — the parsed fields
   - encrypted_key_patient (bytea) — symmetric key encrypted for patient
   - encrypted_key_doctor (bytea) — symmetric key encrypted for doctor
5. Supabase stores ciphertext. Server CANNOT decrypt (no private keys).
```

**Decryption Flow (Patient views prescription):**

```
1. App fetches encrypted_blob + encrypted_key_patient from Supabase
2. Software private key unwrapped via Secure Enclave wrapping key
3. ECDH key agreement (patient software private key + doctor public key) → derive shared secret
4. Unwrap symmetric key using shared secret
5. Decrypt content with AES-256-GCM
6. Plaintext stored in SwiftData (local encrypted database) for offline access
7. Displayed in UI template
```

**Sharing with Additional Recipients (e.g., Patient shares history with new Doctor):**

```
1. Patient's device fetches the encrypted symmetric key for the document
2. Decrypts symmetric key using own private key
3. Re-encrypts symmetric key with new Doctor's public key
4. Uploads new encrypted_key_doctor_{id} to Supabase
5. New doctor can now decrypt the document using their private key
```

**Consent Revocation (Crypto-Enforced):**

```
1. Patient revokes consent for Doctor X
2. Patient's device deletes encrypted_key_doctor_X from Supabase
3. Doctor X's device can no longer fetch or decrypt
4. Any locally cached plaintext on Doctor X's device: app deletes via SwiftData purge on next sync
5. App integrity check: if consent is revoked, local cache is wiped even before sync (belt and suspenders)
```

### 3A.4 On-Device Encrypted Vault (SwiftData)

**Purpose:** Local cache of decrypted medical data for offline access + fast UI rendering.

- Uses **SwiftData** with `ModelConfiguration` → `isStoredInMemoryOnly: false` + `cloudKitDatabase: .none`
- Database file encrypted via **iOS Data Protection** (`NSFileProtectionCompleteUntilFirstUserAuthentication`) — encrypted at rest, accessible after first unlock (allows background notification handling + sync tasks while device is locked)
- Contains: decrypted prescriptions, lab results, medical history, AI summaries, CoreML insights, HealthKit-sourced vitals
- **Never synced to iCloud or any cloud service**
- Wiped automatically if:
  - User logs out
  - Device is reported lost (via MDM if hospital-managed) 
  - App is uninstalled

### 3A.5 HealthKit — Strictly On-Device

- HealthKit data is **read-only into the app** (HR, BP, SpO2, steps, sleep)
- Data is **never written to Supabase** — stays in HealthKit + SwiftData
- Used only for:
  - On-device CoreML progression analysis
  - Patient's local health dashboard
  - On-device trend visualization
- Even the computed CoreML insights from HealthKit data **never leave the device**

### 3A.6 AI Processing — Fully On-Device

| AI Task | Framework | Data Flow | Device Requirement |
|---|---|---|---|
| OCR (document scanning) | Vision | Image → text, in-memory, discarded after extraction | All iOS 26 devices |
| Prescription parsing | Vision + custom logic | Text → structured JSONB, on-device only | All iOS 26 devices |
| Patient summary | Apple Foundation Models | Structured data → plain-language text, stored in SwiftData | A17 Pro+ / M1+ (graceful fallback: show structured data without summary) |
| Clinical summary | Apple Foundation Models | Structured data → clinical text, stored in SwiftData | A17 Pro+ / M1+ (graceful fallback) |
| Drug interaction check | **Deterministic lookup DB** | Medication list → known interactions, on-device | All iOS 26 devices |
| Symptom → department mapping | Rule-based / on-device model | Free text → department suggestion, in-memory | All iOS 26 devices |
| Health progression | Rule-based heuristics (CoreML future) | Historical data → trend classification, stored in SwiftData | All iOS 26 devices |

**Zero external AI API calls with patient data. No OpenAI, no Google, no cloud ML. Everything runs on Apple Neural Engine / GPU on-device.**

### 3A.7 Data Classification Summary

```
🔴 CRITICAL (E2EE + On-Device Only)
   ├── Prescriptions (PDF + structured)
   ├── Lab Results (PDF + structured)  
   ├── Medical History Records
   ├── Diagnoses
   ├── AI Summaries
   └── HealthKit Vitals

🟡 SENSITIVE (E2EE on Supabase)
   ├── Patient profile details — allergies, chronic conditions, emergency contact (in `encrypted_profile`)
   ├── Consent grants
   └── Medication adherence data

🟢 OPERATIONAL (Plaintext on Supabase, RLS-protected)
   ├── Patient basics — name, DOB, gender, blood type (needed for doctor lookup without decryption)
   ├── Appointment metadata (time, status, doctor_id)
   ├── Medication orders (name, qty, payment)
   ├── Inventory levels
   ├── Billing/revenue records  
   ├── Staff management data
   ├── Department info
   └── User public keys
```

---

### 3.3 Consent Management

- Patient grants sharing consent **per-appointment** or **per-doctor** (configurable)
- Consent is stored in a `consent_grants` table with: `patient_id`, `doctor_id`, `appointment_id`, `scope` (medical_history, prescription, test_results), `granted_at`, `revoked_at`
- Patient can **revoke** access at any time from their profile
- Revocation immediately blocks future queries; already-downloaded summaries on doctor side show "Access Revoked"
- All consent changes are audit-logged

---

## 🧩 4. PATIENT FLOW — COMPLETE LIFECYCLE

---

### 4.1 Onboarding

**Steps:**
1. Patient creates account via **Supabase Auth** (Passkeys preferred, password fallback)
2. Profile record created in `patients` table — `role = patient`
3. Basic info collected: name, DOB, gender, blood type, emergency contact
4. Prompt for **HealthKit permissions** (read vitals: heart rate, blood pressure, blood oxygen, steps, sleep)
5. If consented: HealthKit vitals read into **SwiftData local vault only** — never synced to Supabase (see Section 3A.5)
6. Store known allergies, chronic conditions, current medications (self-reported)

**Data ownership:** All onboarding data is owned by the patient. No other role can see it until the patient explicitly shares via consent.

---

### 4.2 Scan Previous Medical History

**Purpose:** Patient can digitize old paper reports during onboarding or at any time.

**Flow:**
1. Patient taps "Add Medical History" → camera/photo picker
2. Document captured or selected
3. **Apple Vision framework** (OCR) extracts text

> **⚠️ OCR Accuracy Note:** Vision excels at **printed text** but has limited accuracy for handwritten prescriptions (medical abbreviations, poor handwriting). For handwritten documents, the system should position **manual entry / digital form** as the primary input path. OCR scan is a convenience fallback for printed documents. The confidence-scoring + manual correction flow (below) mitigates this.
4. Structured extraction parses:
   - Diagnosis
   - Lab values (with units + reference ranges)
   - Medications prescribed
   - Dates
   - Doctor/hospital name
5. Extracted data auto-fills into a **UI template** for patient review/correction
6. On confirm:
   - Raw PDF **encrypted on-device** (AES-256-GCM, patient's key) → uploaded to **Supabase Storage** as encrypted blob
   - Structured data **encrypted on-device** → stored as encrypted JSONB in `medical_records` table
   - Plaintext copy cached in **SwiftData** (local encrypted vault) for offline access
   - Supabase stores only ciphertext — zero-knowledge

**Edge case — OCR failure:**
- If confidence score < threshold, show extracted text with highlighted uncertain fields
- Patient can manually correct
- Option to save as "unstructured" (PDF only, no parsed data)

**Visibility:** Only patient + doctors with active consent grant.

**Future use:** This data feeds into CoreML progression analysis (comparing old vs new).

---

### 4.3 Intelligent Appointment Booking

**Two entry paths:**

| Path | Flow |
|---|---|
| **A — Browse by Department** | Patient selects department → sees available doctors |
| **B — Symptom-Based** | Patient enters symptoms/distress in free text → system maps symptoms to department(s) → suggests doctors |

**Doctor Selection UI:**
- **AirDrop-style card grid** — doctor cards with:
  - Profile photo
  - Name
  - Department tag(s) (e.g., "Cardiology", "General Medicine")
  - Professional designation tag(s) (e.g., "MD", "MBBS", "FRCS")
  - Availability indicator (green/yellow/red)
  - Rating (if applicable)

**Booking Flow:**
1. Patient selects a doctor
2. Doctor's **calendar view** appears (month view)
3. Patient picks a date
4. Only **available time slots** for that day are shown (busy/blocked slots hidden)
5. Patient taps a slot → **"Request Booking"**
6. System creates appointment with status = `pending`

**Approval Flow:**
- Notification sent to **Doctor** (for clinical awareness)
- Notification sent to **Admin** (for operational record-keeping)
- **Doctor approves or declines** the appointment:
  - **Approved** → status = `confirmed`, patient notified
  - **Declined** → status = `declined`, patient notified with reason (optional) + prompted to pick another slot or doctor
- If no response within **24 hours**: auto-reminder to doctor. If no response within **48 hours**: escalate to Admin for manual resolution
- Admin can also approve/decline on operational grounds (e.g., facility unavailable), but this is independent of doctor's clinical approval

**Medical History Sharing (at booking):**
- At booking confirmation, patient is prompted: *"Share your medical history with Dr. [Name] for this appointment?"*
- Options: Share All History / Select Specific Records / Don't Share
- Creates a `consent_grant` record scoped to that appointment
- Doctor can view shared records from their appointment detail screen

**Admin sees:** Appointment time, doctor name, patient ID, department, status.
**Admin does NOT see:** Symptoms entered, medical history, reason for visit.

---

### 4.4 Consultation Completion

**After the in-person/virtual consultation, doctor must do one of:**

1. **Upload Prescription** (if medications or lab tests are recommended)
   - Scan physical prescription via camera → Vision OCR → structured extraction
   - OR fill in digital prescription form directly
2. **Mark "No Prescription Needed"** (consultation only)

**Then doctor marks the appointment as:**

| Option | Effect |
|---|---|
| **Complete** | Appointment status = `completed`. Patient and Admin notified. |
| **Follow-up Required** | Appointment status = `follow_up_pending`. Patient and Admin notified. Follow-up reason recorded (e.g., "Awaiting lab results"). Patient prompted to book follow-up appointment. |

**Rules:**
- Appointment **cannot** be marked complete without either uploading a prescription or explicitly marking "No Prescription"
- Only the assigned doctor can complete their own appointments
- Admin sees status change but never the prescription or follow-up reason

---

### 4.5 Prescription Processing

**When doctor uploads a scanned prescription:**

1. **Vision OCR** extracts text from the document
2. **Structured extraction** parses:
   - Medication name(s)
   - Dosage (e.g., 500mg)
   - Frequency (e.g., twice daily)
   - Duration (e.g., 14 days)
   - Lab tests recommended (if any)
   - Special instructions (e.g., "take after meals")
3. Parsed data auto-fills a **structured UI template** for doctor to review/correct
4. On confirm:
   - PDF **encrypted on-device** with symmetric key → symmetric key wrapped for patient's public key + doctor's public key
   - Encrypted PDF uploaded to Supabase Storage (`/prescriptions/{appointment_id}/`)
   - Encrypted structured data written to `prescriptions` table (`encrypted_structured_data` column)
   - Prescription item details (medication names, dosages, frequencies) are **inside** the encrypted JSONB — NOT stored as plaintext on Supabase
   - When patient purchases medication, only `medication_name` + `quantity` break out to plaintext in `medication_orders` (operationally necessary for pharmacy fulfillment)
   - Supabase stores only ciphertext — **server cannot read prescription content**
   - Doctor's device retains plaintext in local SwiftData vault

**Prescription sent ONLY to patient** (privacy — Admin and staff never see it). Even Supabase infrastructure admins cannot read it.

**AI Summary Layer (fully on-device):**
- **Patient view:** Apple Foundation Models generate a simplified, plain-language summary (e.g., "You've been prescribed Amoxicillin 500mg, take one capsule twice a day for 7 days after meals")
- **Doctor view:** Clinical summary with key values highlighted + comparative history (if previous results available). **Note:** Drug interaction checks use a **deterministic drug interaction database** (structured lookup table bundled with the app), NOT the LLM — Foundation Models only handles natural-language rewording of structured data, never clinical reasoning.
- Summaries generated **on-device** from decrypted data — stored only in SwiftData, never uploaded to Supabase

> **⚠️ Foundation Models Device Requirement:** Apple Foundation Models requires **A17 Pro (iPhone 15 Pro+)** or **M1+ (iPad)**. On devices without Foundation Models capability, structured data is displayed directly in the templated UI without AI summaries. The app gracefully degrades — summaries are a convenience layer, not a functional dependency.

**Edge case — OCR failure:**
- Low-confidence fields highlighted in yellow
- Doctor can manually correct before confirming
- Option to discard scan and fill form manually

---

### 4.6 Prescription Versioning (Updates & Amendments)

**When a follow-up results in an updated prescription:**

1. Doctor can **create a new prescription** (linked to the follow-up appointment) OR **amend the existing one**
2. If amending:
   - System shows the previous prescription with editable fields
   - Doctor scans new document or manually edits
   - Changes tracked as a new `prescription_version` (v1 → v2 → v3...)
   - Diff is computed: added medications, removed medications, dosage changes
3. Patient notified of the updated prescription with a clear summary of **what changed**
4. Medication orders linked to the old version are flagged:
   - If quantity already purchased exceeds new prescription: patient notified, no further purchases allowed for that item
   - If new medications added: patient can now purchase those
   - Reminders auto-updated to reflect new dosages/durations

**Version history** is retained for audit and CoreML progression analysis.

---

### 4.7 Medication Reminder Automation

**Triggered after prescription is parsed and confirmed.**

**Prompt to patient:** *"Would you like to create medication reminders?"*

**If yes:**

For each medication in the prescription:
1. Calculate: `total_quantity = dosage_per_intake × frequency_per_day × duration_days`
2. Create reminders:
   - Time-of-day based on frequency (e.g., 8 AM and 8 PM for "twice daily")
   - Respect special instructions (e.g., "after meals" → align with typical meal times)
   - Duration: matches prescription duration (e.g., 14 days = reminders for 14 days)
3. Reminders created via:
   - **Local notifications** (UNUserNotificationCenter) for push alerts
   - **In-app calendar** entries (stored in SwiftData `calendar_events` table) for visual calendar view
4. Initial reminders created for **full prescribed duration** (even before purchase)

**⚠️ IMPORTANT: Purchase → Reminder Auto-Link**

Reminders are initially set to full prescription duration, but **auto-adjust based on actual purchase:**

| Scenario | Reminder Behavior |
|---|---|
| Patient buys full quantity (e.g., 14 days) | Reminders stay at 14 days |
| Patient buys partial (e.g., 7 days worth) | Reminders **auto-shorten to 7 days** |
| Patient buys more later (e.g., another 5 days) | Reminders **auto-extend to 12 days total** |
| Patient hasn't purchased yet | Reminders stay at full duration but show ⚠️ "Medication not yet purchased" |

**Calculation:**
```
purchased_days = total_quantity_purchased / (dosage_per_intake × frequency_per_day)
reminder_end_date = reminder_start_date + purchased_days
```

**Example:**
```
Prescription: Amoxicillin 500mg, twice daily, 14 days
Total prescribed: 28 capsules

Patient buys: 14 capsules (7 days worth)
→ Reminders auto-set: 7 days only
→ Warning: "You have medication for 7 days. Your prescription is for 14 days."
→ On Day 6: "⚠️ You're running low. Purchase remaining medication?"

Patient then buys 14 more capsules:
→ Reminders auto-extend: +7 days (14 total)
→ Warning cleared
```

**Low stock alert:** When purchased medication covers fewer days than remaining reminders:
- Day before last purchased dose: push notification *"You have 1 day of [Medication] remaining. Purchase more?"*
- Deep links directly to the purchase screen for that prescription item

**Custom reminders:**
- Patient can create custom reminders (not tied to prescriptions) for anything (e.g., "Drink water", "Exercise", "Follow-up call")
- Custom reminders use the same notification + in-app calendar system

**Missed medication tracking:**
- If a reminder fires and patient doesn't mark "Taken" within 1 hour → logged as missed
- Missed doses visible in patient's adherence dashboard
- Feeds into CoreML progression analysis

---

### 4.8 Controlled Medication Purchase System

**🚨 CRITICAL SAFETY RULE:**

> A patient can **ONLY** purchase medication if it was prescribed by a doctor in a written prescription that was scanned and parsed by the system. No ad-hoc purchases. No over-the-counter buying through the app.

**Purchase constraints:**
- Patient can purchase **equal to or less than** the prescribed quantity
- **NEVER more** than prescribed quantity
- System tracks cumulative purchases per prescription item:
  ```
  remaining_allowed = prescribed_total - already_ordered
  ```
- If `remaining_allowed <= 0`: purchase button disabled for that medication
- If prescription has **expired** (past duration end date): disable all purchases, prompt to book follow-up

**Purchase Flow:**
1. Patient views prescription → sees "Purchase Medication" option
2. For each medication:
   - Shows: medication name, prescribed total, already purchased, remaining allowed
   - Patient selects quantity (max = remaining_allowed)
3. Cart summary shown
4. **Dummy payment gateway** (simulated — no real transactions):
   - Order locking (prevents double-purchase race conditions)
   - Simulated payment confirmation (always succeeds after UI flow)
   - Transaction logged in `billing_records`
5. On successful payment:
   - `medication_orders` record created with: `order_id`, `medication_name`, `quantity`, `payment_status`, `prescription_item_id`
   - Inventory decremented in `inventory` table
   - Stock alert if inventory falls below threshold
6. **Auto-link to reminder system:**
   - Calculate `purchased_days = quantity_ordered / (dosage_per_intake × frequency_per_day)`
   - If reminders exist for this `prescription_item_id`: auto-adjust `end_date` to `start_date + total_purchased_days`
   - If no reminders yet: prompt patient to create them (pre-filled with purchased duration)
   - Update `reminders.purchased_quantity` field
   - If `purchased_days < prescribed_days`: schedule low-stock alert for day before last dose
7. Order sent to **Pharmacy Staff** dashboard

**What Pharmacy Staff sees:** Order ID, medication name, quantity, payment status.
**What Pharmacy Staff does NOT see:** Prescription PDF, diagnosis, other medications, patient medical history.

**What Admin sees:** Revenue, stock movement, order count.
**What Admin does NOT see:** What medication was ordered, prescription details.

**Edge case — Out of stock:**
- If medication is out of stock at time of purchase: show "Currently Unavailable"
- Patient can opt for notification when back in stock
- Staff/Admin see stock alert to reorder

**Prescription expiry:**
- Each prescription has a `valid_until` date (computed from `created_at + duration`)
- After expiry: all purchase buttons disabled, patient shown: *"This prescription has expired. Please book a follow-up appointment."*

---

### 4.9 Lab Test Workflow

**Triggered when prescription includes recommended tests.**

**Flow:**

1. Prescription parsed → test items extracted → shown to patient as "Recommended Tests"
2. For each test:
   - Test name
   - Available lab (internal hospital lab)
   - Estimated result turnaround time (e.g., "Results in 2-3 days")
3. Patient chooses:
   - **Book at lab** → select available date/time slot
   - **Schedule home collection** → select date + time window + address confirmation
4. **Dummy payment gateway** before confirmation (same simulated flow as medication payment)
5. On booking:
   - `lab_tests` record created: `test_id`, `patient_id`, `prescribing_doctor_id`, `prescription_id`, `status = booked`, `collection_type` (lab/home)
   - Lab Staff notified of new test order
   - Admin sees booking record (test name, date, patient ID — **never sees results later**)
6. **Consent for doctor copy** — at booking, patient is asked:
   - *"Send a copy of results to Dr. [Name] who prescribed this test?"*
   - Yes / No — stored in `lab_tests.send_to_doctor` flag
   - System knows which doctor to send to via `prescribing_doctor_id`

**Result Upload:**
1. Lab Staff uploads PDF result
2. **Vision OCR** extracts structured data on Lab Staff's device (test name, values, units, reference ranges, flags)
3. Lab Staff's device **encrypts** PDF + structured data:
   - Symmetric key wrapped for **patient's public key**
   - If `send_to_doctor = true`: symmetric key also wrapped for **prescribing doctor's public key**
   - Lab Staff's own copy encrypted with their key (temporary, until delivery confirmed)
4. Encrypted blob uploaded to Supabase — **server sees only ciphertext**
5. Patient's device downloads + decrypts → plaintext stored in local SwiftData vault
6. Patient views results in templated UI with:
   - Apple Foundation Models **simplified summary** (generated on-device from decrypted data)
   - Option to export/share as PDF
7. If `send_to_doctor = true`:
   - Doctor's device downloads + decrypts → plaintext in local SwiftData
   - Doctor sees **clinical summary** (generated on-device)
8. **After confirmed delivery to patient (and doctor if applicable):**
   - Lab Staff's encrypted key reference is **deleted** from Supabase (Lab Staff loses decryption access)
   - Lab Staff's local SwiftData cache **purged**
   - Encrypted blob remains on Supabase (still accessible to patient + doctor with their keys)
   - Only **metadata** retained on lab side (test name, date, status = delivered)
   - Deletion is logged in audit trail

**Deletion timing:**
- Triggered when: patient has opened/downloaded the result AND (doctor has opened/downloaded if `send_to_doctor = true`)
- Grace period: **72 hours** after last delivery confirmation, then auto-purge
- If delivery to doctor fails (e.g., network): retry 3 times over 24 hours. If still failing: notify Admin of delivery failure (without revealing result content), retain lab copy until resolved

**Home Collection specifics:**
- Collection slot managed by Lab Staff
- Lab Staff sees: patient name, address, test name, collection time
- Lab Staff does NOT see: prescription, diagnosis, other tests
- Sample collected → tracked in `lab_tests.status = sample_collected` → results follow same upload flow

---

### 4.10 AI-Powered Summary Layer

**Applies to all reports, prescriptions, and test results.**

**Display:**
- All documents displayed in **custom templated UI** (not raw PDF view)
- PDF is stored but the user interacts with structured, styled data
- Option to **export as PDF** or **share** (via iOS share sheet)

**Summaries via Apple Foundation Models (on-device):**

| Audience | Summary Style |
|---|---|
| Patient | Simplified, plain-language explanation. Risk indicators (normal/attention/critical). Actionable next steps. |
| Doctor | Clinical interpretation. Key values highlighted. Comparative history (if previous results available). **Drug interaction checks** use a **deterministic drug interaction database** (structured lookup table bundled with the app) — the LLM only handles natural-language rewording. |

**Summary is generated on-device** — no medical data sent to ANY external service (not Supabase, not Apple servers, not any AI API). Summaries are stored in **SwiftData only** and are never uploaded.

> **⚠️ Foundation Models Fallback:** On devices without Apple Foundation Models capability (pre-A17 Pro / pre-M1), summaries are not generated. The structured, templated UI displays all data clearly without AI assistance. No feature is blocked — summaries are a convenience enhancement.

---

### 4.11 CoreML Progression Insights

**Purpose:** Track patient health trajectory over time.

> **Implementation Note:** Phase 5 starts with **rule-based heuristics** (e.g., "if metric trending down for 3+ consecutive readings → Improving") exposed through the `MLInsightService` interface. A true CoreML model can be introduced as a future enhancement if suitable training data becomes available. The heuristic engine provides the same API surface, so the transition is transparent to the rest of the app.

**Inputs:**
- Previous medical records (from onboarding scan)
- Current lab results
- Medication timeline (what was prescribed, when, adherence rate)
- HealthKit vitals over time

**Outputs:**
- Health trend classification: **Improving** / **Stable** / **Needs Attention**
- Per-metric trends (e.g., blood sugar trending down, cholesterol stable)
- Graphical visualization with **timeline overlay**:
  - X-axis: time
  - Y-axis: metric value
  - Overlay: medication periods, appointment dates, lifestyle events

**Auto-update medical history:**
- When new test results arrive, patient's medical history profile is **automatically updated**
- Patient receives prompt: *"Your medical history has been updated with your latest [Test Name] results."*
- Patient can review and confirm or manually adjust

**Visibility:**
- Patient sees their own progression dashboard
- Doctor (with consent) sees progression for assigned patients
- Admin sees nothing clinical

---

## 🧠 5. APP INTENTS STRATEGY

### 5.1 Categories

| Category | Behavior | Examples |
|---|---|---|
| **A — Informational (Safe)** | Returns data via Siri/Shortcuts without opening app | "How many appointments tomorrow?" / "Next medication reminder?" / "What's my next appointment?" |
| **B — Sensitive (Open App)** | Triggers app open with deep link — data shown only in-app | "Show my latest report" / "Add prescription" / "Upload lab result" |
| **C — Workflow Acceleration** | Starts a flow in-app via Siri/Shortcuts | "Book appointment with cardiologist" / "Show today's patients" / "Check pharmacy stock" |

### 5.2 Role-Based Intent Registration

| Intent | Patient | Doctor | Lab | Staff | Admin |
|---|---|---|---|---|---|
| Check next appointment | ✅ | ✅ | ❌ | ❌ | ✅ |
| Next medication reminder | ✅ | ❌ | ❌ | ❌ | ❌ |
| Show latest report | ✅ (own) | ✅ (assigned) | ❌ | ❌ | ❌ |
| Book appointment | ✅ | ❌ | ❌ | ❌ | ❌ |
| Show today's patients | ❌ | ✅ | ❌ | ❌ | ✅ |
| Check stock levels | ❌ | ❌ | ❌ | ✅ | ✅ |
| Upload lab result | ❌ | ❌ | ✅ | ❌ | ❌ |

Only intents for the user's role are registered with the system. No cross-role intent leakage.

### 5.3 Siri & Shortcuts
- All informational intents support **Siri voice activation**
- Workflow intents available as **Shortcuts** for automation (e.g., "Morning routine" shortcut that shows today's appointments + pending reminders)

---

## 💾 6. DATABASE DESIGN

### 6.1 Core Tables & Relationships

```
users
├── id (UUID, PK)
├── email
├── role (enum: patient, doctor, lab_staff, pharmacy_staff, admin)
├── public_key (bytea) — E2EE public key (CryptoKit P-256), uploaded at registration
├── key_recovery_hash (text) — hash of recovery mnemonic for verification
├── created_at
├── is_active
└── auth_id (FK → Supabase Auth)

patients
├── id (UUID, PK, FK → users.id)
├── name, dob, gender, blood_type
├── encrypted_profile (bytea) — E2EE: allergies, conditions, emergency contact (encrypted for patient's own key)
└── healthkit_consent (boolean)

doctors
├── id (UUID, PK, FK → users.id)
├── name
├── department_id (FK → departments.id)
├── designation (text) — e.g., "MD, FRCS"
├── tags (text[]) — e.g., ["Cardiology", "Internal Medicine"]
├── availability_schedule (JSONB)
└── is_active

departments
├── id (UUID, PK)
├── name
├── description
└── symptom_keywords (text[]) — for symptom → department mapping

appointments
├── id (UUID, PK)
├── patient_id (FK → patients.id)
├── doctor_id (FK → doctors.id)
├── department_id (FK → departments.id)
├── scheduled_date
├── time_slot
├── status (enum: pending, confirmed, declined, in_progress, completed, follow_up_pending, cancelled)
├── decline_reason (text, nullable)
├── follow_up_reason (text, nullable)
├── parent_appointment_id (FK → appointments.id, nullable) — links follow-ups
├── created_at
└── updated_at

consent_grants
├── id (UUID, PK)
├── patient_id (FK → patients.id)
├── doctor_id (FK → doctors.id)
├── appointment_id (FK → appointments.id, nullable)
├── scope (enum[]: medical_history, prescriptions, test_results)
├── granted_at
├── revoked_at (nullable)
└── is_active (boolean)

medical_records
├── id (UUID, PK)
├── patient_id (FK → patients.id)
├── record_type (enum: scanned_history, lab_result, prescription, healthkit_sync)
├── encrypted_structured_data (bytea) — E2EE: structured JSONB encrypted with per-document symmetric key
├── encrypted_pdf_path (text, nullable) — path to E2EE encrypted blob in Supabase Storage
├── encrypted_keys (JSONB) — { "patient": bytea, "doctor_{id}": bytea } — symmetric key wrapped per recipient
├── ocr_confidence (float, nullable) — plaintext metadata (non-sensitive)
├── source (enum: patient_upload, doctor_upload, lab_upload, system)
├── created_at
└── updated_at

prescriptions
├── id (UUID, PK)
├── appointment_id (FK → appointments.id)
├── doctor_id (FK → doctors.id)
├── patient_id (FK → patients.id)
├── version (integer, default 1)
├── parent_prescription_id (FK → prescriptions.id, nullable) — for versioning
├── encrypted_pdf_path (text) — E2EE encrypted blob in Storage
├── encrypted_structured_data (bytea) — E2EE encrypted JSONB
├── encrypted_keys (JSONB) — { "patient": bytea, "doctor": bytea } — per-recipient wrapped keys
├── valid_until (date) — plaintext (needed for expiry checks without decryption)
├── status (enum: active, superseded, expired) — plaintext metadata
├── created_at
└── updated_at

-- NOTE: summary_patient and summary_clinical are generated on-device
-- and stored ONLY in SwiftData (local vault). Never uploaded to Supabase.

prescription_items (⚠️ LOCAL ONLY — stored in SwiftData, NOT on Supabase)
-- Prescription item details live inside prescriptions.encrypted_structured_data (E2EE).
-- This table exists only in the on-device SwiftData vault for UI rendering.
-- When a patient purchases medication, medication_name + quantity break out
-- to plaintext in medication_orders (necessary for pharmacy fulfillment).
├── id (UUID, PK)
├── prescription_id (UUID — matches prescriptions.id)
├── item_type (enum: medication, lab_test)
├── medication_name (text, nullable)
├── dosage (text, nullable) — e.g., "500mg"
├── frequency (text, nullable) — e.g., "twice daily"
├── frequency_per_day (integer, nullable)
├── duration_days (integer, nullable)
├── total_quantity (integer, computed) — dosage_count × frequency × duration
├── special_instructions (text, nullable)
├── test_name (text, nullable) — if item_type = lab_test
└── created_at

medication_orders
├── id (UUID, PK)
├── prescription_id (FK → prescriptions.id) — links to the E2EE prescription (item details resolved on-device)
├── patient_id (FK → patients.id)
├── medication_name (text) — plaintext (necessary for pharmacy fulfillment)
├── quantity_ordered (integer)
├── payment_status (enum: pending, paid, refunded, failed)
├── order_status (enum: placed, processing, ready, dispensed, cancelled)
├── created_at
└── updated_at

lab_tests
├── id (UUID, PK)
├── patient_id (FK → patients.id)
├── prescription_id (FK → prescriptions.id)
├── prescription_item_id (UUID, nullable) — matches local SwiftData prescription_items.id (no FK, since that table is local-only)
├── prescribing_doctor_id (FK → doctors.id)
├── test_name (text)
├── collection_type (enum: lab, home)
├── scheduled_date
├── time_slot
├── home_address (text, nullable)
├── send_to_doctor (boolean, default false)
├── estimated_turnaround (text) — e.g., "2-3 days"
├── status (enum: booked, sample_collected, processing, results_ready, delivered, deleted)
├── payment_status (enum: pending, paid, refunded)
├── created_at
└── updated_at

lab_results
├── id (UUID, PK)
├── lab_test_id (FK → lab_tests.id)
├── patient_id (FK → patients.id)
├── encrypted_pdf_path (text, nullable) — E2EE encrypted blob; lab's key entry deleted after delivery
├── encrypted_structured_data (bytea) — E2EE encrypted JSONB
├── encrypted_keys (JSONB) — { "patient": bytea, "doctor_{id}": bytea (if consented), "lab": bytea (deleted after delivery) }
├── delivered_to_patient_at (timestamp, nullable)
├── delivered_to_doctor_at (timestamp, nullable)
├── lab_key_deleted_at (timestamp, nullable) — when lab's decryption key was removed
├── created_at
└── updated_at

-- NOTE: summary_patient and summary_clinical for lab results
-- are generated on-device and stored ONLY in SwiftData. Never uploaded.

inventory
├── id (UUID, PK)
├── medication_name (text)
├── stock_quantity (integer)
├── unit (text)
├── reorder_threshold (integer)
├── last_restocked_at
└── updated_at

billing_records
├── id (UUID, PK)
├── patient_id (FK → patients.id)
├── order_type (enum: medication, lab_test)
├── reference_id (UUID) — FK to medication_orders.id or lab_tests.id
├── amount (decimal)
├── payment_method (text)
├── transaction_id (text)
├── status (enum: pending, completed, refunded, failed)
├── created_at
└── updated_at

reminders
├── id (UUID, PK)
├── patient_id (FK → patients.id)
├── prescription_item_id (UUID, nullable) — matches local SwiftData prescription_items.id; NULL for custom reminders
├── type (enum: medication, custom, follow_up, appointment)
├── title (text)
├── time_of_day (time)
├── start_date (date)
├── end_date (date) — auto-adjusted based on purchased quantity
├── prescribed_end_date (date, nullable) — original end date from prescription (immutable)
├── recurrence (text) — e.g., "daily", "twice_daily"
├── prescribed_quantity (integer, nullable) — total from prescription
├── purchased_quantity (integer, default 0) — cumulative purchased, updates on each order
├── is_active (boolean)
├── notification_ids (text[]) — UNNotification identifiers for cancellation/rescheduling
└── created_at

calendar_events (in-app calendar — stored in SwiftData locally + synced metadata to Supabase)
├── id (UUID, PK)
├── patient_id (FK → patients.id)
├── reminder_id (FK → reminders.id, nullable)
├── appointment_id (FK → appointments.id, nullable)
├── title (text)
├── event_type (enum: medication, appointment, follow_up, lab_test, custom)
├── date (date)
├── time (time, nullable)
├── is_all_day (boolean, default false)
├── color_tag (text, nullable) — for UI color coding
├── notes (text, nullable)
├── is_completed (boolean, default false)
└── created_at

health_data (⚠️ LOCAL ONLY — stored in SwiftData, NOT on Supabase)
-- This table exists only in the on-device SwiftData vault.
-- HealthKit-sourced metrics are never uploaded to Supabase.
-- Manual self-reported entries are also stored locally only.
├── id (UUID, PK)
├── patient_id (UUID)
├── metric_type (text) — e.g., "heart_rate", "blood_pressure", "blood_oxygen"
├── value (JSONB) — flexible for different metric shapes
├── recorded_at (timestamp)
├── source (enum: healthkit, manual)
└── synced_at (timestamp, nullable) — always nil (retained for schema compatibility)

audit_log
├── id (UUID, PK)
├── user_id (FK → users.id)
├── action (text) — e.g., "viewed_prescription", "granted_consent", "deleted_lab_copy"
├── resource_type (text)
├── resource_id (UUID)
├── metadata (JSONB)
├── ip_address (text, nullable)
└── created_at

staff_management
├── id (UUID, PK)
├── user_id (FK → users.id)
├── department_id (FK → departments.id, nullable)
├── shift_schedule (JSONB)
├── role_detail (text) — e.g., "Senior Pharmacist", "Lab Technician"
├── managed_by (FK → users.id) — Admin who manages them
└── created_at
```

### 6.2 RLS Policy Summary

| Table | Patient | Doctor | Lab Staff | Pharmacy Staff | Admin |
|---|---|---|---|---|---|
| `patients` | Own row only | Via active consent_grant | ❌ | ❌ | Metadata only (name, id) |
| `prescriptions` | Own only | Own-authored + consented patients | ❌ | ❌ | ❌ |
| `medication_orders` | Own orders | ❌ | ❌ | All orders (limited columns) | Revenue/count only |
| `lab_tests` | Own tests | Tests they prescribed (if consent) | Assigned tests | ❌ | Booking metadata only |
| `lab_results` | Own results | If `send_to_doctor = true` | Upload only (read blocked after deletion) | ❌ | ❌ |
| `medical_records` | Own records | Via consent | ❌ | ❌ | ❌ |
| `inventory` | ❌ | ❌ | ❌ | Full access | Read-only |
| `billing_records` | Own bills | ❌ | ❌ | ❌ | Full access |
| `appointments` | Own | Own schedule | ❌ | ❌ | All (metadata columns only) |
| `audit_log` | ❌ | ❌ | ❌ | ❌ | Read-only |

> **Note:** `prescription_items`, `health_data`, and AI summaries are **local-only** (SwiftData) — they do not exist on Supabase and have no RLS policies.

### 6.3 Swift Data Models

> **Convention:** Supabase-backed models conform to `Codable` (for JSON serialization). SwiftData-only models use `@Model`. All IDs are `UUID`. Dates use `Date` (ISO 8601 on the wire). Enums are `String`-backed for Codable compatibility.

```swift
// MARK: - Enums

enum UserRole: String, Codable, CaseIterable {
    case patient, doctor, labStaff = "lab_staff", pharmacyStaff = "pharmacy_staff", admin
}

enum AppointmentStatus: String, Codable {
    case pending, confirmed, declined, inProgress = "in_progress"
    case completed, followUpPending = "follow_up_pending", cancelled
}

enum ConsentScope: String, Codable {
    case medicalHistory = "medical_history", prescriptions, testResults = "test_results"
}

enum RecordType: String, Codable {
    case scannedHistory = "scanned_history", labResult = "lab_result"
    case prescription, healthkitSync = "healthkit_sync"
}

enum RecordSource: String, Codable {
    case patientUpload = "patient_upload", doctorUpload = "doctor_upload"
    case labUpload = "lab_upload", system
}

enum PrescriptionStatus: String, Codable {
    case active, superseded, expired
}

enum PrescriptionItemType: String, Codable {
    case medication, labTest = "lab_test"
}

enum PaymentStatus: String, Codable {
    case pending, paid, refunded, failed
}

enum OrderStatus: String, Codable {
    case placed, processing, ready, dispensed, cancelled
}

enum BillingOrderType: String, Codable {
    case medication, labTest = "lab_test"
}

enum BillingStatus: String, Codable {
    case pending, completed, refunded, failed
}

enum CollectionType: String, Codable {
    case lab, home
}

enum LabTestStatus: String, Codable {
    case booked, sampleCollected = "sample_collected", processing
    case resultsReady = "results_ready", delivered, deleted
}

enum ReminderType: String, Codable {
    case medication, custom, followUp = "follow_up", appointment
}

enum CalendarEventType: String, Codable {
    case medication, appointment, followUp = "follow_up", labTest = "lab_test", custom
}

enum HealthMetricSource: String, Codable {
    case healthkit, manual
}

// MARK: - Supabase-Backed Models (Codable)

struct AppUser: Codable, Identifiable {
    let id: UUID
    var email: String
    var role: UserRole
    var publicKey: Data?         // E2EE public key (P-256)
    var keyRecoveryHash: String? // hash of recovery mnemonic
    var createdAt: Date
    var isActive: Bool
    var authId: UUID             // FK → Supabase Auth
}

struct Patient: Codable, Identifiable {
    let id: UUID                 // same as users.id
    var name: String
    var dob: Date
    var gender: String
    var bloodType: String?
    var encryptedProfile: Data?  // E2EE: allergies, conditions, emergency contact
    var healthkitConsent: Bool
}

struct Doctor: Codable, Identifiable {
    let id: UUID                 // same as users.id
    var name: String
    var departmentId: UUID
    var designation: String      // e.g., "MD, FRCS"
    var tags: [String]           // e.g., ["Cardiology", "Internal Medicine"]
    var availabilitySchedule: [String: [[String]]]? // JSONB: day → time slots
    var isActive: Bool
}

struct Department: Codable, Identifiable {
    let id: UUID
    var name: String
    var description: String?
    var symptomKeywords: [String] // for symptom → department mapping
}

struct Appointment: Codable, Identifiable {
    let id: UUID
    var patientId: UUID
    var doctorId: UUID
    var departmentId: UUID
    var scheduledDate: Date
    var timeSlot: String
    var status: AppointmentStatus
    var declineReason: String?
    var followUpReason: String?
    var parentAppointmentId: UUID? // links follow-ups
    var createdAt: Date
    var updatedAt: Date
}

struct ConsentGrant: Codable, Identifiable {
    let id: UUID
    var patientId: UUID
    var doctorId: UUID
    var appointmentId: UUID?
    var scope: [ConsentScope]
    var grantedAt: Date
    var revokedAt: Date?
    var isActive: Bool
}

struct MedicalRecord: Codable, Identifiable {
    let id: UUID
    var patientId: UUID
    var recordType: RecordType
    var encryptedStructuredData: Data?  // E2EE JSONB
    var encryptedPdfPath: String?       // path to E2EE blob in Storage
    var encryptedKeys: [String: Data]?  // { "patient": Data, "doctor_{id}": Data }
    var ocrConfidence: Double?          // plaintext metadata
    var source: RecordSource
    var createdAt: Date
    var updatedAt: Date
}

struct Prescription: Codable, Identifiable {
    let id: UUID
    var appointmentId: UUID
    var doctorId: UUID
    var patientId: UUID
    var version: Int
    var parentPrescriptionId: UUID?     // for versioning
    var encryptedPdfPath: String        // E2EE blob in Storage
    var encryptedStructuredData: Data   // E2EE JSONB
    var encryptedKeys: [String: Data]   // { "patient": Data, "doctor": Data }
    var validUntil: Date                // plaintext (needed for expiry checks)
    var status: PrescriptionStatus
    var createdAt: Date
    var updatedAt: Date
}

struct MedicationOrder: Codable, Identifiable {
    let id: UUID
    var prescriptionId: UUID
    var patientId: UUID
    var medicationName: String          // plaintext (pharmacy needs this)
    var quantityOrdered: Int
    var paymentStatus: PaymentStatus
    var orderStatus: OrderStatus
    var createdAt: Date
    var updatedAt: Date
}

struct LabTest: Codable, Identifiable {
    let id: UUID
    var patientId: UUID
    var prescriptionId: UUID
    var prescriptionItemId: UUID?       // matches local SwiftData ID
    var prescribingDoctorId: UUID
    var testName: String
    var collectionType: CollectionType
    var scheduledDate: Date
    var timeSlot: String?
    var homeAddress: String?
    var sendToDoctor: Bool
    var estimatedTurnaround: String?
    var status: LabTestStatus
    var paymentStatus: PaymentStatus
    var createdAt: Date
    var updatedAt: Date
}

struct LabResult: Codable, Identifiable {
    let id: UUID
    var labTestId: UUID
    var patientId: UUID
    var encryptedPdfPath: String?       // E2EE blob
    var encryptedStructuredData: Data?  // E2EE JSONB
    var encryptedKeys: [String: Data]?  // { "patient": Data, "doctor_{id}": Data, "lab": Data }
    var deliveredToPatientAt: Date?
    var deliveredToDoctorAt: Date?
    var labKeyDeletedAt: Date?
    var createdAt: Date
    var updatedAt: Date
}

struct InventoryItem: Codable, Identifiable {
    let id: UUID
    var medicationName: String
    var stockQuantity: Int
    var unit: String
    var reorderThreshold: Int
    var lastRestockedAt: Date?
    var updatedAt: Date
}

struct BillingRecord: Codable, Identifiable {
    let id: UUID
    var patientId: UUID
    var orderType: BillingOrderType
    var referenceId: UUID               // medication_orders.id or lab_tests.id
    var amount: Decimal
    var paymentMethod: String           // always "dummy"
    var transactionId: String
    var status: BillingStatus
    var createdAt: Date
    var updatedAt: Date
}

struct AuditLogEntry: Codable, Identifiable {
    let id: UUID
    var userId: UUID
    var action: String
    var resourceType: String
    var resourceId: UUID
    var metadata: [String: String]?
    var ipAddress: String?
    var createdAt: Date
}

struct StaffManagement: Codable, Identifiable {
    let id: UUID
    var userId: UUID
    var departmentId: UUID?
    var shiftSchedule: [String: [[String]]]? // JSONB
    var roleDetail: String
    var managedBy: UUID
    var createdAt: Date
}

struct Reminder: Codable, Identifiable {
    let id: UUID
    var patientId: UUID
    var prescriptionItemId: UUID?       // matches local SwiftData ID; nil for custom
    var type: ReminderType
    var title: String
    var timeOfDay: String               // "HH:mm" format
    var startDate: Date
    var endDate: Date                   // auto-adjusted based on purchased quantity
    var prescribedEndDate: Date?        // original from prescription (immutable)
    var recurrence: String              // "daily", "twice_daily", etc.
    var prescribedQuantity: Int?
    var purchasedQuantity: Int
    var isActive: Bool
    var notificationIds: [String]       // UNNotification identifiers
    var createdAt: Date
}

struct CalendarEvent: Codable, Identifiable {
    let id: UUID
    var patientId: UUID
    var reminderId: UUID?
    var appointmentId: UUID?
    var title: String
    var eventType: CalendarEventType
    var date: Date
    var time: String?                   // "HH:mm" format, nil for all-day
    var isAllDay: Bool
    var colorTag: String?
    var notes: String?
    var isCompleted: Bool
    var createdAt: Date
}

// MARK: - SwiftData-Only Models (Local Vault)

import SwiftData

@Model
final class PrescriptionItem {
    var id: UUID
    var prescriptionId: UUID
    var itemType: String            // "medication" or "lab_test"
    var medicationName: String?
    var dosage: String?             // e.g., "500mg"
    var frequency: String?          // e.g., "twice daily"
    var frequencyPerDay: Int?
    var durationDays: Int?
    var totalQuantity: Int?         // dosage_count × frequency × duration
    var specialInstructions: String?
    var testName: String?
    var createdAt: Date

    init(id: UUID = UUID(), prescriptionId: UUID, itemType: String,
         medicationName: String? = nil, dosage: String? = nil,
         frequency: String? = nil, frequencyPerDay: Int? = nil,
         durationDays: Int? = nil, specialInstructions: String? = nil,
         testName: String? = nil) {
        self.id = id
        self.prescriptionId = prescriptionId
        self.itemType = itemType
        self.medicationName = medicationName
        self.dosage = dosage
        self.frequency = frequency
        self.frequencyPerDay = frequencyPerDay
        self.durationDays = durationDays
        self.totalQuantity = (frequencyPerDay ?? 0) * (durationDays ?? 0)
        self.specialInstructions = specialInstructions
        self.testName = testName
        self.createdAt = Date()
    }
}

@Model
final class HealthDataEntry {
    var id: UUID
    var patientId: UUID
    var metricType: String          // "heart_rate", "blood_pressure", etc.
    var value: Data                 // JSON-encoded flexible shape
    var recordedAt: Date
    var source: String              // "healthkit" or "manual"

    init(id: UUID = UUID(), patientId: UUID, metricType: String,
         value: Data, recordedAt: Date, source: String) {
        self.id = id
        self.patientId = patientId
        self.metricType = metricType
        self.value = value
        self.recordedAt = recordedAt
        self.source = source
    }
}

@Model
final class AISummary {
    var id: UUID
    var sourceType: String          // "prescription", "lab_result", "medical_record"
    var sourceId: UUID              // FK to the source record
    var patientSummary: String?     // plain-language summary
    var clinicalSummary: String?    // clinical summary (doctor view)
    var generatedAt: Date

    init(id: UUID = UUID(), sourceType: String, sourceId: UUID,
         patientSummary: String? = nil, clinicalSummary: String? = nil) {
        self.id = id
        self.sourceType = sourceType
        self.sourceId = sourceId
        self.patientSummary = patientSummary
        self.clinicalSummary = clinicalSummary
        self.generatedAt = Date()
    }
}

@Model
final class ProgressionInsight {
    var id: UUID
    var patientId: UUID
    var metricType: String          // "blood_sugar", "blood_pressure", etc.
    var trend: String               // "improving", "stable", "needs_attention"
    var dataPoints: Data            // JSON array of historical values
    var computedAt: Date

    init(id: UUID = UUID(), patientId: UUID, metricType: String,
         trend: String, dataPoints: Data) {
        self.id = id
        self.patientId = patientId
        self.metricType = metricType
        self.trend = trend
        self.dataPoints = dataPoints
        self.computedAt = Date()
    }
}
```

> **Coding Key Strategy:** All Supabase `Codable` models use a shared `CodingKeys` enum (not shown for brevity) to map `camelCase` Swift properties to `snake_case` Postgres columns. Use `JSONDecoder.keyDecodingStrategy = .convertFromSnakeCase` globally in `SupabaseService`.

---

## 💳 7. DUMMY PAYMENT GATEWAY

**Implementation:** Fully simulated dummy payment gateway. **No real money is transacted.** The gateway mimics a real payment flow (card entry UI, processing animation, confirmation screen) but always results in a successful transaction after the UI flow completes.

**Features:**
- Dummy card entry screen (accepts any test card number, e.g., 4242 4242 4242 4242)
- Simulated processing delay (1-2 seconds with animation)
- Order locking (optimistic locking to prevent double-purchase race conditions)
- Stock decrement on successful simulated payment (atomic transaction)
- Transaction logging in `billing_records` (with `payment_method = "dummy"`)
- Refund simulation (Admin-initiated, updates `billing_records.status = refunded`, restores inventory)
- Payment statuses: `pending → completed | failed | refunded`
- No Stripe, Apple Pay, or any real payment SDK integration

**Applies to:**
- Medication purchases
- Lab test bookings (lab visit or home collection)

---

## 🔔 8. ADDITIONAL INTELLIGENCE FEATURES

### 8.1 Emergency Share
- Patient can grant **temporary, time-limited access** to their full medical history
- Use case: emergency room visit, second opinion
- Creates a `consent_grant` with `scope = all`, auto-expires after configurable duration (default 24 hours)
- Revocable at any time

### 8.2 Missed Medication Tracking
- Reminder fires → patient has 1 hour to mark "Taken"
- If not marked: logged as `missed` in `medication_adherence` table
- Weekly adherence percentage shown on patient dashboard
- Feeds into CoreML progression model

### 8.3 Smart Follow-Up Reminders
- If doctor marks `follow_up_pending`: patient gets reminder to book follow-up
- If lab results are back and `send_to_doctor = true`: doctor gets notification to review
- If follow-up not booked within X days: escalating reminders to patient

### 8.4 Auto-Update Medical History
- When new test results or prescriptions arrive → patient's medical history record auto-updated
- Patient prompted to confirm updates
- Old values retained as version history (never overwritten)

### 8.5 Appointment Reminders
- 24-hour and 1-hour reminders before scheduled appointments
- Sent via local notifications
- Displayed on **in-app calendar** (not system calendar)

### 8.6 Export & Share
- All reports, prescriptions, and test results can be exported as **PDF**
- Share via iOS share sheet (AirDrop, Messages, Mail, etc.)
- Exported PDF includes structured template layout (not raw scan)

---

## 🏗 9. ARCHITECTURE

### 9.1 Pattern
**MVVM** with strict separation:
- **Model:** Data structures, Supabase models, HealthKit models
- **ViewModel:** Business logic, state management, async operations (Swift Concurrency)
- **View:** SwiftUI views, declarative UI

### 9.2 Core Services

| Service | Responsibility |
|---|---|
| `AuthService` | Supabase Auth, Passkeys (custom WebAuthn relying party via Edge Functions), session management, role routing |
| `SupabaseService` | Database CRUD, RLS-aware queries, Realtime subscriptions (Combine) |
| `HealthKitService` | Read vitals (read-only), permission management, local-only sync to SwiftData |
| `VisionService` | OCR processing, confidence scoring, structured extraction |
| `PrescriptionParser` | Prescription-specific OCR → structured data, medication calculation |
| `ReminderService` | Local notifications (UNUserNotificationCenter) + in-app calendar management, purchase→reminder auto-link |
| `CalendarService` | In-app calendar CRUD (SwiftData `calendar_events`), date-based queries, color coding, appointment/medication/custom event aggregation |
| `MLInsightService` | Rule-based health progression heuristics (CoreML-ready interface for future upgrade), trend classification |
| `SummaryService` | Apple Foundation Models integration for report/prescription summaries (graceful no-op on unsupported devices) |
| `DrugInteractionService` | Deterministic drug interaction lookup database, contraindication checks (no LLM) |
| `IntentService` | App Intents registration, role-based intent filtering, Siri/Shortcuts |
| `ConsentService` | Consent grant/revoke management, audit logging |
| `PaymentService` | Dummy payment gateway (simulated flow), order locking, transaction logging |
| `InventoryService` | Stock management, reorder alerts, stock decrement |
| `CryptoService` | Two-layer E2EE: software P-256 key pair (CryptoKit) wrapped by Secure Enclave device key; AES-256-GCM encrypt/decrypt; ECDH key agreement; per-recipient key wrapping/unwrapping; mnemonic-based recovery |
| `VaultService` | SwiftData encrypted local vault management (NSFileProtectionCompleteUntilFirstUserAuthentication), cache lifecycle, purge on logout/revoke |

### 9.3 Feature Modules (Separate Views + ViewModels per Role)

```
HospitalMS/
├── App/
│   ├── HospitalMSApp.swift
│   └── AppRouter.swift (role-based navigation)
├── Core/
│   ├── Models/
│   ├── Services/ (all services above)
│   ├── Extensions/
│   └── Utilities/
├── Features/
│   ├── Auth/ (login, registration, passkeys)
│   ├── Patient/
│   │   ├── Onboarding/
│   │   ├── Dashboard/
│   │   ├── Appointments/
│   │   ├── MedicalHistory/
│   │   ├── Prescriptions/
│   │   ├── LabTests/
│   │   ├── Medication/ (purchase + reminders)
│   │   ├── Progression/ (CoreML insights)
│   │   └── Settings/
│   ├── Doctor/
│   │   ├── Dashboard/
│   │   ├── Appointments/
│   │   ├── PatientRecords/
│   │   ├── Prescriptions/ (upload + manage)
│   │   └── FollowUps/
│   ├── Lab/
│   │   ├── Dashboard/
│   │   ├── TestOrders/
│   │   └── ResultUpload/
│   ├── Staff/ (Pharmacy)
│   │   ├── Dashboard/
│   │   ├── Orders/
│   │   └── Inventory/
│   └── Admin/
│       ├── Dashboard/
│       ├── UserManagement/
│       ├── StaffManagement/
│       ├── Reports/ (operational analytics)
│       ├── Billing/
│       └── Inventory/ (read-only view)
├── Intents/ (App Intents definitions)
└── Resources/
```

---

## 🚨 10. NON-FUNCTIONAL REQUIREMENTS

### 10.1 Performance
- **Load time:** App responsive even on slow network connections
- **Data capacity:** Handle large volumes of data (medical records, images, PDFs)
- **Concurrency:** Support concurrent users (doctors + patients + staff simultaneously)
- **Zero memory leaks** — verified via Instruments
- **Zero Auto Layout constraint warnings/conflicts**
- **Efficient image/PDF handling:** Lazy loading, caching, background processing for OCR

### 10.2 Security
- **Passkeys** as primary authentication (FIDO2/WebAuthn implemented via **custom WebAuthn relying party on Supabase Edge Functions** — Supabase Auth does not natively support Passkeys)
- Email/password fallback with **two-factor authentication** (TOTP via Supabase Auth MFA)
- **End-to-End Encryption (E2EE)** for all medical content — Supabase is a zero-knowledge relay
- **Apple CryptoKit** (P-256 ECDH) + **Secure Enclave** (device-bound wrapping key) for key management (see Section 3A.3 two-layer architecture)
- **AES-256-GCM** symmetric encryption for document content
- **ECDH key agreement** (P-256) for per-recipient key wrapping
- All data encrypted **at rest** (Supabase encryption for operational data, E2EE for medical data) and **in transit** (TLS 1.3)
- **On-device encrypted vault** (SwiftData + NSFileProtectionCompleteUntilFirstUserAuthentication) for local plaintext cache
- **HIPAA/GDPR** compliance-aware design:
  - Minimum necessary access principle
  - Audit trail for all sensitive data access
  - Right to deletion (patient can request data purge + key destruction)
  - Consent-based data sharing with **crypto-enforced** revocation (delete recipient's key access)
  - **Note:** Full HIPAA compliance requires organizational measures (BAA with Supabase, documented policies, breach notification) beyond app architecture
- Role-based access enforced at **database level** (RLS), not just UI level
- No sensitive data in logs, crash reports, or analytics
- **Key recovery** via 24-word mnemonic backup (generated at registration) — derives software private key, NOT Secure Enclave key
- HealthKit data **never leaves device** — no Supabase sync, no cloud backup

### 10.3 Usability
- User-friendly, intuitive interface following **Apple Human Interface Guidelines**
- Consistent navigation patterns across all role views
- Accessibility: **VoiceOver, Dynamic Type, High Contrast** support
- Onboarding walkthrough for first-time users

### 10.4 Scalability
- Database schema supports adding new departments, test types, medication categories without schema changes (JSONB flexibility)
- Feature module architecture allows adding new role views independently
- API layer abstracts Supabase — can be swapped for another backend

### 10.5 Reliability
- Graceful **offline handling**: queue actions when offline, sync when connectivity returns
- Retry logic for failed network requests (exponential backoff)
- Data consistency maintained via database transactions (atomic operations for payments + stock)
- Zero warnings policy in production builds
- Crash-free rate target: **99.5%+**

### 10.6 Accessibility
- Full **VoiceOver** support across all screens
- **Dynamic Type** support (all text scales)
- Sufficient color contrast ratios (WCAG 2.1 AA)
- Haptic feedback for critical actions (payment confirmation, appointment booking)
- Support for Switch Control and other assistive technologies

---

## 📦 11. DELIVERABLES & SUBMISSIONS

1. **Codebase** — Full Xcode project, clean architecture, documented
2. **App Video Demo** — Walkthrough of all role flows
3. **Memory Profile Screenshot** — Instruments showing zero leaks
4. **Flow Diagrams** — Patient flow, Doctor flow, Lab flow, Staff flow, Admin flow
5. **Database Schema Diagram** — ER diagram with relationships
6. **RLS Policy Documentation** — Per-table access rules

---

## 🚫 12. CONSTRAINTS

- **Single hospital deployment only** — not multi-tenant, not SaaS
- **iOS 26+ / iPadOS 26+** minimum
- All medical data **end-to-end encrypted** — Supabase stores only ciphertext (zero-knowledge backend)
- Operational data encrypted at rest + in transit (standard Supabase encryption + TLS)
- No cross-role data leakage — enforced at database level (RLS) AND cryptographic level (E2EE keys)
- No medical data visible to Admin — ever (Admin has no decryption keys for medical tables)
- No plaintext medical data on Supabase — ever (encrypted before upload, decrypted only on authorized devices)
- On-device AI only for medical data processing — no external AI API calls with patient data
- HealthKit data never leaves the device — no cloud sync, no Supabase upload
- AI summaries generated and stored locally only (SwiftData) — never uploaded
- Prescription required for any medication purchase — no exceptions
- Lab results: encrypted key for Lab Staff deleted after confirmed delivery (crypto-enforced deletion)
- E2EE software private keys **wrapped** by Secure Enclave device key — software key is recoverable via mnemonic; Secure Enclave wrapping key is non-exportable (device-bound)
- Apple Foundation Models features require A17 Pro+ / M1+ — app must gracefully degrade on older hardware

---

## 🎯 13. SYSTEM GOAL

Build a:

> **Privacy-first, AI-assisted, closed-loop, clinically responsible hospital management ecosystem for a single hospital deployment on Apple platforms.**

This is:
- ✅ A clinically aware, role-isolated healthcare platform
- ✅ A privacy-by-design system with consent management
- ✅ An AI-enhanced (on-device) medical data processing system
- ✅ A complete hospital operations management tool

This is **NOT**:
- ❌ A generic CRUD app
- ❌ A healthcare marketplace
- ❌ A multi-hospital SaaS platform
- ❌ A telemedicine-only app

---

## 📋 14. IMPLEMENTATION PHASES (Recommended)

### Phase 1 — Foundation (Weeks 1-3)
- Supabase setup (Auth, Database, Storage, RLS)
- User roles + authentication (Passkeys + fallback)
- **CryptoService**: Two-layer E2EE key generation (software P-256 + Secure Enclave wrapping key), mnemonic recovery flow
- **VaultService**: SwiftData encrypted local vault setup (NSFileProtectionCompleteUntilFirstUserAuthentication)
- Basic patient/doctor/admin registration (with public key provisioning)
- Role-based navigation shell

### Phase 2 — Core Patient Flow (Weeks 4-6)
- Patient onboarding + HealthKit integration (on-device only, no cloud sync)
- Medical history scan (Vision OCR → E2EE encrypt → Supabase)
- Appointment booking (department browse + symptom-based)
- Doctor calendar + slot management
- Appointment approval/decline flow
- Consent-based key sharing (patient grants doctor decryption access)

### Phase 3 — Clinical Workflow (Weeks 7-9)
- Prescription upload + OCR parsing
- Prescription versioning
- Consultation completion flow
- Follow-up management
- Consent management system

### Phase 4 — Medication & Lab (Weeks 10-12)
- Controlled medication purchase system
- Dummy payment gateway (simulated)
- Pharmacy staff dashboard + inventory management
- Lab test booking (lab + home collection)
- Lab result upload + auto-deletion

### Phase 5 — Intelligence Layer (Weeks 13-15)
- Apple Foundation Models summaries (patient + clinical) with graceful fallback on unsupported devices
- Drug interaction lookup database (deterministic, not LLM)
- Rule-based health progression heuristics (via `MLInsightService`, CoreML-ready interface for future upgrade)
- Medication reminders (notifications + in-app calendar)
- Purchase → reminder auto-link system
- Missed medication tracking
- Auto-update medical history

### Phase 6 — Polish & Intents (Weeks 16-17)
- App Intents (Siri + Shortcuts)
- Admin reporting & analytics dashboard
- Export/share as PDF
- Emergency share feature
- iPad layout adaptations

### Phase 7 — Quality & Submission (Week 18)
- Memory profiling (zero leaks verification)
- Constraint audit (zero warnings)
- Accessibility audit (VoiceOver, Dynamic Type)
- Video demo recording
- Flow diagrams + documentation

---

**END OF MASTER PROMPT**
