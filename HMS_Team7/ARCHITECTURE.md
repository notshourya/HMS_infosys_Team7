# HMS — Architecture & Flow Documentation

> Hospital Management System — Privacy-first, AI-assisted, clinically responsible hospital management on Apple platforms.

---

## Table of Contents

1. [System Architecture](#1-system-architecture)
2. [Service Layer Design](#2-service-layer-design)
3. [E2EE Key Management](#3-e2ee-key-management)
4. [Role-Based Access Model](#4-role-based-access-model)
5. [Patient Flow](#5-patient-flow)
6. [Doctor Flow](#6-doctor-flow)
7. [Lab Staff Flow](#7-lab-staff-flow)
8. [Pharmacy Staff Flow](#8-pharmacy-staff-flow)
9. [Admin Flow](#9-admin-flow)
10. [Appointment Booking Flow](#10-appointment-booking-flow)
11. [Prescription Lifecycle](#11-prescription-lifecycle)
12. [Medication Purchase Flow](#12-medication-purchase-flow)
13. [Consent & Emergency Share](#13-consent--emergency-share)
14. [Data Flow & Privacy](#14-data-flow--privacy)
15. [Accessibility Architecture](#15-accessibility-architecture)
16. [Memory Safety](#16-memory-safety)

---

## 1. System Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                       HMS App (iOS 26+)                     │
│                                                             │
│  ┌─────────────┐  ┌──────────────┐  ┌───────────────────┐  │
│  │   SwiftUI    │  │  SwiftData   │  │   Apple Frameworks │  │
│  │   Views      │  │  Local Store │  │   HealthKit       │  │
│  │   (Feature   │  │  (Encrypted) │  │   Vision          │  │
│  │    Modules)  │  │              │  │   CryptoKit       │  │
│  └──────┬───────┘  └──────┬───────┘  │   Foundation ML   │  │
│         │                 │          │   EventKit        │  │
│         ▼                 ▼          │   PDFKit          │  │
│  ┌──────────────────────────────┐    └───────────────────┘  │
│  │        Service Layer         │                           │
│  │  ┌────────┐ ┌────────────┐   │                           │
│  │  │ Auth   │ │ Crypto     │   │                           │
│  │  │Service │ │ Service    │   │                           │
│  │  ├────────┤ ├────────────┤   │                           │
│  │  │ Data   │ │ Vault      │   │                           │
│  │  │ Store  │ │ Service    │   │                           │
│  │  ├────────┤ ├────────────┤   │                           │
│  │  │Health  │ │ Vision     │   │                           │
│  │  │Kit Svc │ │ Service    │   │                           │
│  │  ├────────┤ ├────────────┤   │                           │
│  │  │Calendar│ │ Reminder   │   │                           │
│  │  │Service │ │ Service    │   │                           │
│  │  ├────────┤ ├────────────┤   │                           │
│  │  │Payment │ │ Inventory  │   │                           │
│  │  │Service │ │ Service    │   │                           │
│  │  ├────────┤ ├────────────┤   │                           │
│  │  │Consent │ │ ML Insight │   │                           │
│  │  │Service │ │ Service    │   │                           │
│  │  ├────────┤ ├────────────┤   │                           │
│  │  │Drug    │ │ Summary    │   │                           │
│  │  │Interact│ │ Service    │   │                           │
│  │  ├────────┤ ├────────────┤   │                           │
│  │  │PDF     │ │ HMS DB     │   │                           │
│  │  │Export  │ │ Service    │   │                           │
│  │  └────────┘ └────────────┘   │                           │
│  └──────────────┬───────────────┘                           │
│                 │                                           │
└─────────────────┼───────────────────────────────────────────┘
                  │ TLS 1.3
                  ▼
         ┌────────────────┐
         │    Supabase     │
         │  ┌────────────┐ │
         │  │ Auth       │ │
         │  │ (Passkeys) │ │
         │  ├────────────┤ │
         │  │ PostgreSQL │ │
         │  │ (RLS)      │ │
         │  ├────────────┤ │
         │  │ Storage    │ │
         │  │ (E2EE)     │ │
         │  └────────────┘ │
         └────────────────┘
```

### Key Principles
- **Zero-knowledge backend**: Supabase stores only ciphertext for medical data
- **On-device AI only**: No patient data sent to external AI APIs
- **HealthKit stays local**: Never synced to any cloud service
- **Crypto-enforced access**: Consent revocation = key deletion (not just UI hiding)
- **Single hospital deployment**: Not multi-tenant

---

## 2. Service Layer Design

All services are `ObservableObject` classes held as `@StateObject` in `HMSApp` (app entry point) and injected via `.environmentObject()` throughout the view hierarchy.

| Service | Responsibility |
|---------|---------------|
| `AuthService` | Authentication, session management, role determination |
| `HMSDataStore` | Supabase CRUD operations, data caching |
| `CryptoService` | P-256 ECDH key generation, AES-256-GCM encryption/decryption, key wrapping |
| `VaultService` | SwiftData encrypted local vault (NSFileProtectionComplete) |
| `HealthKitService` | On-device HealthKit data fetching (heart rate, steps, sleep, SpO2, BP) |
| `VisionService` | On-device OCR via Apple Vision framework |
| `CalendarService` | EventKit integration, appointment calendar management |
| `ReminderService` | UNUserNotificationCenter, medication reminders, follow-up reminders |
| `PaymentService` | Simulated payment gateway, transaction tracking |
| `InventoryService` | Pharmacy stock management, low-stock alerts |
| `ConsentService` | Crypto-enforced consent grants/revocations, emergency share |
| `MLInsightService` | On-device health progression analysis, CoreML-ready interface |
| `DrugInteractionService` | Deterministic drug interaction database lookup |
| `SummaryService` | Apple Foundation Models summaries with graceful fallback |
| `PDFExportService` | Structured PDF generation for prescriptions, reports |
| `HMSDatabaseService` | Low-level Supabase database abstraction |

### Dependency Graph

```
HMSApp
 ├── AuthService (standalone)
 ├── HMSDataStore → HMSDatabaseService
 ├── CryptoService (standalone)
 ├── VaultService (standalone)
 ├── HealthKitService (standalone)
 ├── VisionService (standalone)
 ├── CalendarService → HMSDataStore
 ├── ReminderService → HMSDataStore
 ├── PaymentService → HMSDataStore
 ├── InventoryService → HMSDataStore
 ├── ConsentService → HMSDatabaseService, CryptoService
 ├── MLInsightService (standalone)
 ├── DrugInteractionService (standalone)
 ├── SummaryService → HMSDataStore
 └── PDFExportService (standalone)
```

---

## 3. E2EE Key Management

### Two-Layer Key Architecture

```
┌─────────────────────────────────────────────────────────┐
│                    Patient Device                       │
│                                                         │
│  ┌──────────────────┐    ┌────────────────────────────┐ │
│  │  Secure Enclave   │    │  Software Key (P-256)      │ │
│  │  Device Key       │───▶│  Wrapped by SE key         │ │
│  │  (non-exportable) │    │  Recoverable via mnemonic  │ │
│  └──────────────────┘    └────────────┬───────────────┘ │
│                                       │                  │
│                                       ▼                  │
│                           ┌───────────────────────┐      │
│                           │  AES-256-GCM          │      │
│                           │  Encrypt medical data │      │
│                           └───────────┬───────────┘      │
│                                       │                  │
└───────────────────────────────────────┼──────────────────┘
                                        │ Ciphertext only
                                        ▼
                               ┌────────────────┐
                               │   Supabase      │
                               │   (zero-know.)  │
                               └────────────────┘
```

### Key Exchange (Consent Grant)

```
Patient                              Doctor
   │                                    │
   │  1. Doctor requests access         │
   │◄───────────────────────────────────│
   │                                    │
   │  2. Patient approves consent       │
   │  3. Patient wraps own data key     │
   │     with Doctor's public key       │
   │     (ECDH + AES key wrap)          │
   │                                    │
   │  4. Wrapped key → Supabase         │
   │───────────────────────────────────▶│
   │                                    │
   │  5. Doctor fetches wrapped key     │
   │  6. Doctor unwraps with own        │
   │     private key → data key         │
   │  7. Doctor decrypts patient data   │
   │                                    │
   │  REVOCATION:                       │
   │  Patient deletes Doctor's          │
   │  wrapped key from Supabase         │
   │  → Doctor can no longer decrypt    │
   │    (even cached ciphertext)        │
   │                                    │
```

### Key Recovery

```
Registration                          Recovery
    │                                     │
    │  1. Generate P-256 keypair          │  1. Enter 24-word mnemonic
    │  2. Derive 24-word mnemonic         │  2. Derive seed
    │     from private key seed           │  3. Regenerate P-256 key
    │  3. Show to user (one-time)         │  4. Re-wrap with new device's
    │  4. Wrap private key with           │     Secure Enclave key
    │     Secure Enclave device key       │
    │  5. Upload public key to            │
    │     Supabase (plaintext OK)         │
    │                                     │
```

---

## 4. Role-Based Access Model

```
┌─────────────────────────────────────────────────────────────┐
│                    Access Control Layers                     │
├─────────────┬───────────────┬───────────────┬───────────────┤
│   Layer 1   │   Layer 2     │   Layer 3     │   Layer 4     │
│   UI Role   │   Supabase    │   E2EE Keys   │   Audit Log   │
│   Routing   │   RLS         │   Crypto      │   Immutable   │
├─────────────┼───────────────┼───────────────┼───────────────┤
│  Patient    │ Own data only │ Own keys +    │ All actions   │
│             │               │ granted       │ logged        │
├─────────────┼───────────────┼───────────────┼───────────────┤
│  Doctor     │ Assigned pts  │ Only with     │ All actions   │
│             │ only          │ consent key   │ logged        │
├─────────────┼───────────────┼───────────────┼───────────────┤
│  Lab Staff  │ Assigned labs │ Test results  │ All actions   │
│             │ only          │ key (deleted  │ logged        │
│             │               │ after upload) │               │
├─────────────┼───────────────┼───────────────┼───────────────┤
│  Pharmacy   │ Prescriptions │ Rx verify key│ All actions   │
│  Staff      │ only          │ (read-only)  │ logged        │
├─────────────┼───────────────┼───────────────┼───────────────┤
│  Admin      │ Ops data only │ NO medical   │ All actions   │
│             │               │ keys — ever  │ logged        │
└─────────────┴───────────────┴───────────────┴───────────────┘
```

---

## 5. Patient Flow

```
┌──────────┐     ┌──────────────┐     ┌────────────────┐
│ Welcome  │────▶│   Sign Up /  │────▶│  Onboarding    │
│ Screen   │     │   Login      │     │  HealthKit +   │
└──────────┘     └──────────────┘     │  Watch Setup   │
                                      └───────┬────────┘
                                              │
                                              ▼
                                   ┌──────────────────┐
                                   │ Patient Dashboard │
                                   │ • Today's appts   │
                                   │ • Health metrics   │
                                   │ • Adherence score  │
                                   │ • Quick actions    │
                                   └────────┬──────────┘
                                            │
                 ┌──────────┬───────────┬────┼────┬──────────┬──────────┐
                 ▼          ▼           ▼    ▼    ▼          ▼          ▼
          ┌──────────┐ ┌────────┐ ┌────────┐ ┌────────┐ ┌────────┐ ┌────────┐
          │Appoint-  │ │Medical │ │Prescrip│ │Medica- │ │Lab     │ │Settings│
          │ments     │ │History │ │tions   │ │tion    │ │Tests   │ │•Consent│
          │•Book     │ │•OCR    │ │•View   │ │•View   │ │•Book   │ │•Emerg  │
          │•View     │ │ Scan   │ │•PDF    │ │•Buy    │ │•Results│ │ Share  │
          │•Cancel   │ │•Upload │ │        │ │•Track  │ │•Track  │ │•Profile│
          └──────────┘ └────────┘ └────────┘ └────────┘ └────────┘ └────────┘
                                                │
                                                ▼
                                   ┌─────────────────────┐
                                   │ Progression          │
                                   │ • Health trends      │
                                   │ • AI insights        │
                                   │ • Adherence calendar │
                                   └─────────────────────┘
```

### Patient Tab Navigation (9 tabs)
1. **Dashboard** — Overview, health metrics, quick actions
2. **Appointments** — View/book/cancel appointments
3. **Calendar** — Monthly view with appointments, reminders, medications
4. **Medical History** — OCR scan, upload, encrypted storage
5. **Prescriptions** — View prescriptions from doctors
6. **Medication** — Purchase medications, track orders, set reminders
7. **Lab Tests** — Book tests, view results
8. **Progression** — Health trends, AI insights, adherence tracking
9. **Settings** — Consent management, emergency share, profile

---

## 6. Doctor Flow

```
                              ┌──────────────────┐
                              │ Doctor Dashboard  │
                              │ • Today's appts   │
                              │ • Patient queue    │
                              │ • Quick stats      │
                              └────────┬──────────┘
                                       │
              ┌────────────┬───────────┼───────────┬────────────┐
              ▼            ▼           ▼           ▼            ▼
       ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌──────────┐
       │Appoint-  │ │Patients  │ │Prescrip- │ │Follow-   │ │Schedule  │
       │ments     │ │•List     │ │tions     │ │Ups       │ │•Manage   │
       │•Approve  │ │•Records  │ │•Upload   │ │•Send     │ │ Slots    │
       │•Decline  │ │•Consent  │ │•Version  │ │ Remind   │ │•Block    │
       │•Complete │ │ Check    │ │•OCR Parse│ │•Override │ │ Time     │
       └──────────┘ └──────────┘ └──────────┘ └──────────┘ └──────────┘
              │
              ▼
       ┌──────────────────┐
       │ Consultation     │
       │ Completion       │
       │ • Diagnosis      │
       │ • Prescription   │
       │ • Follow-up      │
       │ • Lab orders     │
       └──────────────────┘
```

### Doctor Tab Navigation (7 tabs)
1. **Dashboard** — Overview, today's appointments, quick actions
2. **Appointments** — Approve/decline/complete appointments
3. **Patients** — Patient list with consent-verified access
4. **Prescriptions** — Upload, version, OCR-parse prescriptions
5. **Follow-Ups** — Manage and send follow-up reminders
6. **Schedule** — Manage availability slots
7. **Settings** — Profile, preferences

---

## 7. Lab Staff Flow

```
                              ┌──────────────────┐
                              │  Lab Dashboard    │
                              │ • Pending orders  │
                              │ • Quick stats     │
                              │ • Quick actions   │
                              └────────┬──────────┘
                                       │
              ┌────────────────────────┼────────────────────────┐
              ▼                        ▼                        ▼
       ┌──────────────┐        ┌──────────────┐        ┌──────────────┐
       │ Test Orders   │        │ Result Upload │        │ Dashboard    │
       │ • View queue  │        │ • Upload PDF  │        │ • Analytics  │
       │ • Update      │        │ • E2EE encrypt│        │ • Turn-      │
       │   status      │        │ • Auto-delete │        │   around     │
       │ • Sample      │        │   Lab key     │        │   metrics    │
       │   collection  │        │   after       │        │              │
       │               │        │   delivery    │        │              │
       └──────────────┘        └──────────────┘        └──────────────┘
```

### Lab Result Upload Flow

```
Lab Staff                     System                      Patient
   │                            │                            │
   │  1. Upload result PDF      │                            │
   │───────────────────────────▶│                            │
   │                            │  2. Encrypt with           │
   │                            │     patient's public key   │
   │                            │                            │
   │                            │  3. Store ciphertext       │
   │                            │     on Supabase            │
   │                            │                            │
   │                            │  4. Update status:         │
   │                            │     resultsReady           │
   │                            │                            │
   │                            │  5. Notify patient         │
   │                            │────────────────────────────▶
   │                            │                            │
   │                            │  6. Patient confirms       │
   │                            │     delivery               │
   │                            │◄────────────────────────────
   │                            │                            │
   │  7. DELETE Lab Staff's     │                            │
   │     decryption key         │                            │
   │◄───────────────────────────│                            │
   │  (crypto-enforced deletion)│                            │
   │                            │                            │
```

---

## 8. Pharmacy Staff Flow

```
                              ┌──────────────────┐
                              │ Pharmacy Dashboard│
                              │ • Pending orders  │
                              │ • Low stock alerts│
                              │ • Revenue stats   │
                              └────────┬──────────┘
                                       │
              ┌────────────────────────┼────────────────────────┐
              ▼                        ▼                        ▼
       ┌──────────────┐        ┌──────────────┐        ┌──────────────┐
       │ Orders        │        │ Inventory    │        │ Dashboard    │
       │ • View orders │        │ • Stock mgmt │        │ • Analytics  │
       │ • Verify Rx   │        │ • Low stock  │        │ • Revenue    │
       │ • Process     │        │   alerts     │        │   tracking   │
       │ • Dispense    │        │ • Reorder    │        │              │
       └──────────────┘        └──────────────┘        └──────────────┘
```

---

## 9. Admin Flow

```
                              ┌──────────────────┐
                              │  Admin Dashboard  │
                              │ • KPI cards       │
                              │ • Revenue chart   │
                              │ • Department stats│
                              └────────┬──────────┘
                                       │
     ┌──────────┬──────────┬───────────┼───────────┬──────────┬──────────┐
     ▼          ▼          ▼           ▼           ▼          ▼          ▼
┌────────┐┌────────┐┌──────────┐┌──────────┐┌──────────┐┌────────┐┌────────┐
│User    ││Staff   ││Billing   ││Reports   ││Analytics ││Inventory││Dash-  │
│Manage  ││Manage  ││•Revenue  ││•Generate ││•KPIs     ││•Global ││board  │
│•Create ││•Assign ││•Payment  ││•Export   ││•Trends   ││ Stock  ││•Over- │
│•Disable││•Roles  ││ Records  ││ PDF      ││•Dept     ││ View   ││ view  │
│•Audit  ││•Dept   ││•Invoices ││          ││ Stats    ││        ││       │
└────────┘└────────┘└──────────┘└──────────┘└──────────┘└────────┘└───────┘

CRITICAL: Admin has NO access to medical data.
No decryption keys. No patient records. Operational data only.
```

---

## 10. Appointment Booking Flow

```
Patient                        System                       Doctor
   │                              │                            │
   │  1. Select Department        │                            │
   │  OR Describe Symptoms        │                            │
   │───────────────────────────▶  │                            │
   │                              │  2. Match department       │
   │                              │     / suggest doctors      │
   │                              │                            │
   │  3. Select Doctor            │                            │
   │───────────────────────────▶  │                            │
   │                              │  4. Fetch available        │
   │                              │     time slots             │
   │                              │                            │
   │  5. Select Date + Slot       │                            │
   │───────────────────────────▶  │                            │
   │                              │                            │
   │  6. Review + Consent         │                            │
   │     (data sharing consent    │                            │
   │      for appointment)        │                            │
   │───────────────────────────▶  │                            │
   │                              │  7. Create appointment     │
   │                              │     (status: pending)      │
   │                              │                            │
   │                              │  8. Notify doctor          │
   │                              │────────────────────────────▶
   │                              │                            │
   │                              │  9. Doctor approves        │
   │                              │◄────────────────────────────
   │                              │                            │
   │  10. Confirmation            │                            │
   │◄──────────────────────────── │                            │
   │                              │                            │
   │  11. Calendar event created  │                            │
   │      + Reminder scheduled    │                            │
   │                              │                            │
```

### Booking Steps (Multi-step form)
1. **Choose Method** — Browse by Department OR Describe Symptoms
2. **Select Doctor** — From department or AI-suggested
3. **Select Date** — Calendar picker with available dates
4. **Select Time Slot** — From doctor's available slots
5. **Review & Consent** — Confirm details + grant data sharing consent
6. **Confirmation** — Success with calendar integration

---

## 11. Prescription Lifecycle

```
┌────────────┐     ┌───────────────┐     ┌──────────────┐
│  Doctor     │     │   OCR Parse   │     │  E2EE        │
│  Uploads    │────▶│   (Vision)    │────▶│  Encrypt     │
│  Rx Image   │     │   Extract     │     │  + Upload    │
└────────────┘     │   Structured  │     └──────┬───────┘
                   │   Data        │            │
                   └───────────────┘            ▼
                                      ┌──────────────────┐
                                      │   Supabase       │
                                      │   (ciphertext)   │
                                      └────────┬─────────┘
                                               │
                    ┌──────────────────────────┤
                    ▼                          ▼
             ┌──────────────┐          ┌──────────────┐
             │  Patient     │          │  Pharmacy    │
             │  Views Rx    │          │  Verifies Rx │
             │  (decrypt)   │          │  (read-only) │
             └──────┬───────┘          └──────────────┘
                    │
                    ▼
             ┌──────────────┐
             │  Purchase    │
             │  Medication  │
             │  (Rx-gated)  │
             └──────────────┘

Versioning: Each edit creates a new version (parentPrescriptionId → chain)
Status: draft → active → expired / superseded
```

---

## 12. Medication Purchase Flow

```
Patient                        System                    Pharmacy Staff
   │                              │                            │
   │  1. View active Rx           │                            │
   │  2. Select medications       │                            │
   │───────────────────────────▶  │                            │
   │                              │  3. Verify Rx validity     │
   │                              │     (not expired,          │
   │                              │      not already filled)   │
   │                              │                            │
   │                              │  4. Check drug             │
   │                              │     interactions           │
   │                              │     (DrugInteractionSvc)   │
   │                              │                            │
   │  5. Review cart + total      │                            │
   │  6. Process payment          │                            │
   │     (simulated gateway)      │                            │
   │───────────────────────────▶  │                            │
   │                              │  7. Create order           │
   │                              │     (status: pending)      │
   │                              │                            │
   │                              │  8. Deduct inventory       │
   │                              │────────────────────────────▶
   │                              │                            │
   │                              │  9. Auto-schedule          │
   │                              │     medication reminders   │
   │                              │                            │
   │  10. Confirmation            │                            │
   │◄──────────────────────────── │                            │
   │                              │                            │
```

---

## 13. Consent & Emergency Share

### Standard Consent Flow

```
   ┌──────────────────────────────────────────────┐
   │              ConsentManagementView            │
   │                                               │
   │  ┌─────────────────────────────────────────┐  │
   │  │  Active Consents                        │  │
   │  │  ┌──────────────┐  ┌──────────────┐     │  │
   │  │  │ Dr. Smith    │  │ Dr. Patel    │     │  │
   │  │  │ Scopes:      │  │ Scopes:      │     │  │
   │  │  │ • History    │  │ • Rx         │     │  │
   │  │  │ • Rx         │  │ • Test Results│    │  │
   │  │  │ [Revoke]     │  │ [Revoke]     │     │  │
   │  │  └──────────────┘  └──────────────┘     │  │
   │  └─────────────────────────────────────────┘  │
   │                                               │
   │  Revoke Action:                               │
   │  1. Haptic warning feedback                   │
   │  2. Confirmation dialog                       │
   │  3. Delete doctor's wrapped key from Supabase │
   │  4. Audit log entry                           │
   │  5. Cancel any pending auto-revocation task   │
   │  6. Haptic success/error feedback             │
   └──────────────────────────────────────────────┘
```

### Emergency Share Flow

```
Patient                        System                       Doctor
   │                              │                            │
   │  1. Grant emergency access   │                            │
   │     (24-hour default)        │                            │
   │───────────────────────────▶  │                            │
   │                              │  2. Wrap ALL data keys     │
   │                              │     for doctor's pubkey    │
   │                              │                            │
   │                              │  3. Create consent         │
   │                              │     (all scopes)           │
   │                              │                            │
   │                              │  4. Schedule auto-revoke   │
   │                              │     task (tracked,         │
   │                              │     cancellable)           │
   │                              │                            │
   │                              │  5. Doctor gets full       │
   │                              │     access                 │
   │                              │────────────────────────────▶
   │                              │                            │
   │  ... 24 hours later ...      │                            │
   │                              │  6. Auto-revoke fires      │
   │                              │     DELETE wrapped keys    │
   │                              │                            │
   │  OR: Patient manually revokes│                            │
   │  → Cancel auto-revoke task   │                            │
   │  → DELETE wrapped keys       │                            │
   │  → Immediate crypto lockout  │                            │
   │                              │                            │
```

---

## 14. Data Flow & Privacy

### What Goes Where

```
┌────────────────────────────────────────────────────────────┐
│                        ON DEVICE ONLY                      │
│                                                            │
│  • HealthKit data (heart rate, steps, SpO2, BP, sleep)     │
│  • AI summaries (Foundation Models output → SwiftData)     │
│  • ML insights (progression analysis → SwiftData)          │
│  • Private keys (Secure Enclave wrapped)                   │
│  • Mnemonic seed (shown once, user responsibility)         │
│  • Decrypted medical records (in-memory only)              │
│  • OCR processing (Vision framework, on-device)            │
│  • Drug interaction lookups (local database)               │
└────────────────────────────────────────────────────────────┘

┌────────────────────────────────────────────────────────────┐
│                    SUPABASE (ENCRYPTED)                     │
│                                                            │
│  E2EE (ciphertext, zero-knowledge):                        │
│  • Medical history records                                 │
│  • Prescriptions (encrypted PDF + structured data)         │
│  • Lab test results                                        │
│  • Consent grants + wrapped keys                           │
│                                                            │
│  Standard encryption (at rest + TLS):                      │
│  • User profiles (name, email, role)                       │
│  • Appointments (scheduling data)                          │
│  • Payment transactions                                    │
│  • Inventory records                                       │
│  • Audit logs                                              │
│  • Public keys                                             │
└────────────────────────────────────────────────────────────┘
```

---

## 15. Accessibility Architecture

### Infrastructure (`AccessibilityModifiers.swift`)

| Component | Purpose |
|-----------|---------|
| `AccessibleCardModifier` | Groups card children into single VoiceOver element |
| `.accessibleStat(label:value:)` | KPI cards read as "label: value" |
| `.accessibilityDecorative()` | Hides decorative images from VoiceOver |
| `Font.scaledBody/Caption/Small` | Dynamic Type aware font variants |
| `MinimumTouchTargetModifier` | Ensures 44×44pt minimum touch targets |
| `HighContrastModifier` | Adjusts opacity for "Increase Contrast" |
| `ReduceMotionModifier` | Skips animations for "Reduce Motion" |
| `.accessibilityAnnounce(_:trigger:)` | Programmatic VoiceOver announcements |
| `HapticService` | Centralized haptic feedback (selection/impact/success/warning/error) |

### Haptic Feedback Map

| Action | Haptic Type | Location |
|--------|-------------|----------|
| Login success | `.success()` | LoginView |
| Login failure | `.error()` | LoginView |
| Appointment booked | `.success()` | AppointmentBookingView |
| Payment complete | `.success()` | MedicationPurchaseView |
| Consent revoked | `.warning()` | ConsentManagementView |
| Consent granted | `.success()` | ConsentManagementView |
| Emergency access | `.success()` / `.error()` | EmergencyShareView |
| Quick action tap | `.selection()` | Dashboard views |
| Settings row tap | `.selection()` | SettingsRow |
| Success overlay | `.success()` | SuccessOverlayView |

### VoiceOver Coverage
- All `Image(systemName:)` decorative icons → `.accessibilityHidden(true)`
- All interactive cards → `.accessibilityElement(children: .combine)` + descriptive label
- All headers → `.accessibilityAddTraits(.isHeader)`
- All buttons → `.accessibilityAddTraits(.isButton)` + label
- All text fields → `.accessibilityLabel` + `.accessibilityValue`
- All modals → `.accessibilityAddTraits(.isModal)`

---

## 16. Memory Safety

### Design Principles

1. **All services are `@StateObject` at app root** — app-lifetime, no premature deallocation
2. **All views are SwiftUI structs** — value types, no retain cycles possible
3. **`[weak self]` in class closures** — VisionService VNRecognizeTextRequest callback
4. **Tracked `Task` cancellation** — ConsentService auto-revocation tasks stored in dictionary, cancelled on manual revoke and in `deinit`
5. **`.task {}` modifier** — auto-cancelled by SwiftUI on view removal (managed lifecycle)
6. **`withCheckedContinuation`** — HealthKit queries wrapped safely, closures called exactly once
7. **No `Timer` or `DispatchQueue.asyncAfter`** — all async work uses structured concurrency

### Task Lifecycle

```
SwiftUI .task { }          Button Task { }           ConsentService Task
     │                          │                          │
     │ Auto-cancelled on        │ Short-lived,             │ Tracked in
     │ view disappear           │ completes when           │ autoRevocationTasks
     │ (managed by SwiftUI)     │ async op finishes        │ dictionary
     │                          │                          │
     │ No cleanup needed        │ No cleanup needed        │ Cancelled on:
     │                          │ (captures env objects    │ • Manual revoke
     │                          │  which are app-lifetime) │ • Service deinit
     │                          │                          │
```

---

## Database Schema Overview

### Core Tables (Supabase PostgreSQL)

| Table | RLS Policy | Encryption |
|-------|-----------|------------|
| `users` | Own profile only | Standard |
| `appointments` | Patient: own / Doctor: assigned | Standard |
| `prescriptions` | Patient: own / Doctor: own created | E2EE |
| `prescription_items` | Via prescription access | E2EE |
| `medical_records` | Patient: own / Doctor: with consent | E2EE |
| `lab_tests` | Patient: own / Lab: assigned | E2EE |
| `lab_results` | Patient: own / Lab: assigned (auto-delete key) | E2EE |
| `consent_grants` | Patient: own / Doctor: granted to | Standard |
| `public_keys` | All authenticated users (read) | Plaintext |
| `wrapped_keys` | Recipient only | E2EE |
| `medications` | All authenticated (read) | Standard |
| `inventory` | Pharmacy staff + Admin | Standard |
| `orders` | Patient: own / Pharmacy: all | Standard |
| `payment_transactions` | Patient: own / Admin: all | Standard |
| `audit_logs` | Admin only (immutable, append-only) | Standard |
| `departments` | All authenticated (read) | Standard |
| `time_slots` | Doctor: own / Patient: read | Standard |

### RLS Policy Pattern
```sql
-- Example: prescriptions table
CREATE POLICY "patients_own_prescriptions" ON prescriptions
  FOR SELECT USING (auth.uid() = patient_id);

CREATE POLICY "doctors_own_created" ON prescriptions
  FOR ALL USING (auth.uid() = doctor_id);

-- Admin has NO policy on prescriptions (zero access)
```

---

*Generated as part of Phase 7 — Quality & Submission*
*HMS — Hospital Management System*
