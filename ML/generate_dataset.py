#!/usr/bin/env python3
"""
generate_dataset.py — Synthetic Health Progression Dataset Generator
HMS CoreML Pipeline · Team 7

Generates realistic patient health data with medication effects for
training 3 CoreML models:
    1. HealthTrendClassifier      (improving / stable / needs_attention)
    2. HealthRiskRegressor        (P(metric exits normal range in 7 days))
    3. MedAssociationRegressor    (association score 0-1, NOT causal)

Split strategy
--------------
Patient-level split → no data leakage.
  • 70 % train  (700 patients)
  • 15 % val    (150 patients)
  • 15 % test   (150 patients)

Within each patient the first 30 days are used only for feature-window
warm-up.  Rows are generated from day 30 → day (N - 7) so that the
7-day-ahead risk label is always computable.

Label Definitions (precise)
---------------------------
trend:
    "improving"       → 7d rolling avg is ≥ 5 % closer to the normal-range
                         midpoint compared to the previous 7d avg, AND the
                         current value is still outside normal.
    "needs_attention" → current value is outside normal AND 7d avg is moving
                         ≥ 2 % further from normal (or staying flat outside).
    "stable"          → everything else.

risk_7d:
    Fraction of the next 7 calendar days where the metric is outside the
    normal range (continuous 0.0 – 1.0).

med_association:
    When a medication of a relevant drug class for this metric is active:
        improvement_rate × adherence_pct  (clamped 0-1).
    When no relevant med is active:
        baseline noise ∈ [0, 0.3].
    NOTE: this is statistical *association*, not causal effectiveness.

Usage
-----
    python generate_dataset.py            # default 1000 patients
    python generate_dataset.py --patients 500
"""

import argparse
import numpy as np
import pandas as pd
from pathlib import Path

np.random.seed(42)

# ──────────────────────────────────────────────────────────────
# Configuration
# ──────────────────────────────────────────────────────────────

NUM_DAYS = 90
FEATURE_WINDOW = 30        # warm-up days (no rows emitted)
PREDICTION_HORIZON = 7     # look-ahead for risk label
OUTPUT_DIR = Path(__file__).parent / "data"

# Normal ranges  (must match HealthMetricType.normalRange in Swift)
METRIC_CONFIG = {
    "heart_rate":               {"low": 60,   "high": 100,   "noise": 3.0,   "floor": 40,  "ceil": 180},
    "blood_pressure_systolic":  {"low": 90,   "high": 120,   "noise": 4.0,   "floor": 70,  "ceil": 200},
    "blood_pressure_diastolic": {"low": 60,   "high": 80,    "noise": 3.0,   "floor": 40,  "ceil": 130},
    "blood_oxygen":             {"low": 95,   "high": 100,   "noise": 0.5,   "floor": 80,  "ceil": 100},
    "blood_sugar":              {"low": 70,   "high": 100,   "noise": 5.0,   "floor": 40,  "ceil": 300},
    "steps":                    {"low": 5000, "high": 15000, "noise": 1500,  "floor": 0,   "ceil": 30000},
    "sleep_hours":              {"low": 7,    "high": 9,     "noise": 0.5,   "floor": 2,   "ceil": 14},
    "resting_heart_rate":       {"low": 50,   "high": 80,    "noise": 2.0,   "floor": 35,  "ceil": 120},
    "respiratory_rate":         {"low": 12,   "high": 20,    "noise": 1.0,   "floor": 8,   "ceil": 35},
}

# Drug classes (must match DRUG_CLASSES list embedded in Swift wrapper)
DRUG_CLASSES = [
    "antihypertensive",
    "antidiabetic",
    "beta_blocker",
    "bronchodilator",
    "analgesic",
    "antibiotic",
]

# Drug-class → metric → daily drift when adherent & outside normal
DRUG_EFFECTS = {
    "antihypertensive": {
        "blood_pressure_systolic": -0.8,
        "blood_pressure_diastolic": -0.5,
        "heart_rate": -0.1,
    },
    "antidiabetic": {
        "blood_sugar": -1.5,
    },
    "beta_blocker": {
        "heart_rate": -0.5,
        "resting_heart_rate": -0.3,
        "blood_pressure_systolic": -0.3,
    },
    "bronchodilator": {
        "blood_oxygen": 0.05,
        "respiratory_rate": -0.1,
    },
    "analgesic": {},
    "antibiotic": {},
}

AGE_BUCKETS = ["18-30", "31-45", "46-60", "60+"]

# ──────────────────────────────────────────────────────────────
# Patient simulator
# ──────────────────────────────────────────────────────────────

def generate_patient(patient_id: int) -> dict:
    """Return a dict with patient attributes + daily metric arrays."""
    age = np.random.choice(AGE_BUCKETS, p=[0.15, 0.30, 0.35, 0.20])
    older = age in ("46-60", "60+")
    has_diabetes     = np.random.random() < (0.30 if older else 0.10)
    has_hypertension = np.random.random() < (0.25 if older else 0.05)
    has_cardiac      = np.random.random() < (0.15 if older else 0.02)

    # Assign medications (condition-aware)
    meds: list[str] = []
    if has_hypertension and np.random.random() < 0.80:
        meds.append(np.random.choice(["antihypertensive", "beta_blocker"]))
    if has_diabetes and np.random.random() < 0.85:
        meds.append("antidiabetic")
    if has_cardiac and np.random.random() < 0.70:
        meds.append("beta_blocker")
    if np.random.random() < 0.20:
        extra = np.random.choice(["analgesic", "antibiotic", "bronchodilator"])
        if extra not in meds:
            meds.append(extra)
    meds = list(set(meds))[:3]

    adherence = float(np.clip(np.random.normal(0.80, 0.15), 0.30, 1.0))
    med_start_day = int(np.random.randint(0, 15)) if meds else 0

    # ── Simulate daily vitals ──
    daily: dict[str, np.ndarray] = {}
    for metric, cfg in METRIC_CONFIG.items():
        lo, hi = cfg["low"], cfg["high"]
        mid = (lo + hi) / 2
        span = hi - lo

        # 60 % patients start near-normal; 40 % start outside
        if np.random.random() < 0.60:
            baseline = np.random.normal(mid, span * 0.15)
        else:
            direction = np.random.choice([-1, 1])
            baseline = mid + direction * np.random.uniform(span * 0.3, span * 0.6)

        val = baseline
        series = np.empty(NUM_DAYS)
        for d in range(NUM_DAYS):
            noise = np.random.normal(0, cfg["noise"])

            # Medication effect (adhered fraction × taper near normal)
            med_eff = 0.0
            if d >= med_start_day:
                for mc in meds:
                    eff = DRUG_EFFECTS.get(mc, {}).get(metric, 0.0)
                    dist = abs(val - mid) / max(span / 2, 1e-6)
                    taper = min(dist, 1.0)
                    med_eff += eff * adherence * taper

            # Weak homeostasis
            homeo = (mid - val) * 0.005
            # Age drift
            age_drift = 0.0
            if age == "60+" and metric in (
                "blood_pressure_systolic", "blood_sugar", "resting_heart_rate"
            ):
                age_drift = np.random.normal(0.02, 0.01)

            val = val + noise + med_eff + homeo + age_drift
            val = np.clip(val, cfg["floor"], cfg["ceil"])
            series[d] = val

        daily[metric] = series

    return dict(
        patient_id=patient_id,
        age_bucket=age,
        has_diabetes=has_diabetes,
        has_hypertension=has_hypertension,
        has_cardiac=has_cardiac,
        medications=meds,
        adherence_pct=adherence,
        med_start_day=med_start_day,
        daily=daily,
    )


# ──────────────────────────────────────────────────────────────
# Feature engineering + labelling
# ──────────────────────────────────────────────────────────────

def compute_features_and_labels(patient: dict) -> list[dict]:
    """Return a list of feature-row dicts for one patient."""
    daily = patient["daily"]
    meds  = patient["medications"]
    rows: list[dict] = []

    for metric, cfg in METRIC_CONFIG.items():
        lo, hi = cfg["low"], cfg["high"]
        mid = (lo + hi) / 2
        values = daily[metric]

        for day in range(FEATURE_WINDOW, NUM_DAYS - PREDICTION_HORIZON):
            win7  = values[day - 6  : day + 1]
            win30 = values[day - 29 : day + 1]
            prev7 = values[day - 13 : day - 6]
            fut7  = values[day + 1  : day + 1 + PREDICTION_HORIZON]

            cur   = values[day]
            avg7  = float(np.mean(win7))
            avg30 = float(np.mean(win30))
            std7  = float(np.std(win7))
            prev_avg7 = float(np.mean(prev7)) if len(prev7) > 0 else avg7
            pct7  = (avg7 - prev_avg7) / max(abs(prev_avg7), 1e-6) * 100

            # 30d percent change (vs prior 30d)
            if day >= 60:
                prev30 = float(np.mean(values[day - 59 : day - 29]))
            else:
                prev30 = avg30
            pct30 = (avg30 - prev30) / max(abs(prev30), 1e-6) * 100

            min7 = float(np.min(win7))
            max7 = float(np.max(win7))
            dist_norm = (cur - mid) / max((hi - lo) / 2, 1e-6)

            # ── LABELS ──

            # Trend
            prev_dist = abs(prev_avg7 - mid)
            curr_dist = abs(avg7 - mid)
            improvement = (prev_dist - curr_dist) / max(prev_dist, 1e-6)
            in_normal = lo <= cur <= hi
            moving_away = curr_dist > prev_dist * 1.02

            if improvement >= 0.05 and not in_normal:
                trend = "improving"
            elif not in_normal and moving_away:
                trend = "needs_attention"
            else:
                trend = "stable"

            # Risk 7d
            oor = sum(1 for v in fut7 if v < lo or v > hi)
            risk_7d = oor / len(fut7) if len(fut7) > 0 else 0.0

            # Med-association (NOT causal)
            relevant = any(
                metric in DRUG_EFFECTS.get(mc, {}) for mc in meds
            )
            if relevant and day >= patient["med_start_day"]:
                imp_rate = max(0.0, improvement)
                med_assoc = float(np.clip(imp_rate * patient["adherence_pct"], 0, 1))
            else:
                med_assoc = float(np.clip(0.1 + np.random.normal(0, 0.05), 0, 0.3))

            # Med one-hot
            med_flags = {f"med_{dc}": (1.0 if dc in meds else 0.0) for dc in DRUG_CLASSES}

            rows.append(dict(
                patient_id=patient["patient_id"],
                day=day,
                metric_type=metric,
                # ── features ──
                metric_current=round(cur, 2),
                metric_avg_7d=round(avg7, 2),
                metric_avg_30d=round(avg30, 2),
                metric_std_7d=round(std7, 2),
                metric_pct_change_7d=round(pct7, 2),
                metric_pct_change_30d=round(pct30, 2),
                metric_min_7d=round(min7, 2),
                metric_max_7d=round(max7, 2),
                metric_distance_from_normal=round(dist_norm, 4),
                readings_count=len(win30),
                medication_count=len(meds),
                **med_flags,
                med_days_since_start=max(0, day - patient["med_start_day"]) if meds else 0,
                med_adherence_pct=round(patient["adherence_pct"], 3),
                age_bucket=patient["age_bucket"],
                has_comorbidity_diabetes=1.0 if patient["has_diabetes"] else 0.0,
                has_comorbidity_hypertension=1.0 if patient["has_hypertension"] else 0.0,
                has_comorbidity_cardiac=1.0 if patient["has_cardiac"] else 0.0,
                # ── labels ──
                trend=trend,
                risk_7d=round(risk_7d, 4),
                med_association=round(med_assoc, 4),
            ))

    return rows


# ──────────────────────────────────────────────────────────────
# Main
# ──────────────────────────────────────────────────────────────

def main():
    parser = argparse.ArgumentParser(description="Generate synthetic HMS health dataset")
    parser.add_argument("--patients", type=int, default=1000, help="Number of patients (default 1000)")
    args = parser.parse_args()
    n = args.patients

    print(f"Generating synthetic data for {n} patients × {NUM_DAYS} days × {len(METRIC_CONFIG)} metrics …")

    patients = [generate_patient(i) for i in range(n)]

    # Patient-level split
    ids = np.arange(n)
    np.random.shuffle(ids)
    split_train = int(n * 0.70)
    split_val   = int(n * 0.85)
    train_ids = set(ids[:split_train])
    val_ids   = set(ids[split_train:split_val])
    test_ids  = set(ids[split_val:])

    train_rows, val_rows, test_rows = [], [], []

    for i, pat in enumerate(patients):
        if i % 200 == 0:
            print(f"  Processing patient {i}/{n} …")
        rows = compute_features_and_labels(pat)
        pid = pat["patient_id"]
        if pid in train_ids:
            train_rows.extend(rows)
        elif pid in val_ids:
            val_rows.extend(rows)
        else:
            test_rows.extend(rows)

    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    train_df = pd.DataFrame(train_rows)
    val_df   = pd.DataFrame(val_rows)
    test_df  = pd.DataFrame(test_rows)

    train_df.to_csv(OUTPUT_DIR / "train.csv", index=False)
    val_df.to_csv(OUTPUT_DIR / "val.csv",   index=False)
    test_df.to_csv(OUTPUT_DIR / "test.csv",  index=False)

    print(f"\n{'─'*50}")
    print(f"Train : {len(train_df):>8,} rows  ({len(train_ids)} patients)")
    print(f"Val   : {len(val_df):>8,} rows  ({len(val_ids)} patients)")
    print(f"Test  : {len(test_df):>8,} rows  ({len(test_ids)} patients)")
    print(f"{'─'*50}")
    print(f"\nTrend distribution (train):")
    print(train_df["trend"].value_counts(normalize=True).round(3).to_string())
    print(f"\nRisk_7d stats  (train):  mean={train_df['risk_7d'].mean():.3f}  std={train_df['risk_7d'].std():.3f}")
    print(f"Med_assoc stats (train): mean={train_df['med_association'].mean():.3f}  std={train_df['med_association'].std():.3f}")
    print(f"\nSaved to {OUTPUT_DIR.resolve()}")


if __name__ == "__main__":
    main()
