# HMS CoreML Health Progression Pipeline

Three on-device models for patient health trend analysis, 7-day risk prediction, and medication-health association scoring.

> **Disclaimer:** All models are trained on synthetic data and produce _decision-support_ output only. They do **not** constitute medical diagnosis. The app always displays a disclaimer to users.

## Architecture

```
┌──────────────────────┐     ┌───────────────────────────┐
│  generate_dataset.py │────▶│  data/{train,val,test}.csv │
└──────────────────────┘     └─────────────┬─────────────┘
                                           │
                             ┌─────────────▼─────────────┐
                             │     train_models.py        │
                             └─────────────┬─────────────┘
                                           │
                   ┌───────────────────────┼───────────────────────┐
                   ▼                       ▼                       ▼
     HealthTrendClassifier    HealthRiskRegressor    MedAssociationRegressor
           .mlmodel                .mlmodel                .mlmodel
                   │                       │                       │
                   └───────────────────────┼───────────────────────┘
                                           │
                             ┌─────────────▼─────────────┐
                             │     MLInsightService.swift  │
                             │  (CoreML + heuristic fallback)│
                             └───────────────────────────┘
```

## Three Models (not one multi-output)

| # | Model | Type | Output | Notes |
|---|-------|------|--------|-------|
| 1 | **HealthTrendClassifier** | GBT Classifier | `improving` · `stable` · `needs_attention` | + class probabilities for confidence gating |
| 2 | **HealthRiskRegressor** | GBT Regressor | 0.0 – 1.0 | P(metric exits normal range in next 7 days) |
| 3 | **MedAssociationRegressor** | GBT Regressor | 0.0 – 1.0 | Statistical *association*, **not** causal effectiveness |

## Label Definitions

**Trend** (categorical):
- `improving` → 7-day avg is ≥ 5% closer to normal-range midpoint vs prior 7-day avg, AND current value is outside normal
- `needs_attention` → current value outside normal AND 7-day avg moving ≥ 2% further from normal
- `stable` → everything else

**risk_7d** (continuous):
- Fraction of next 7 days where the metric is outside normal range (0.0 – 1.0)

**med_association** (continuous):
- improvement_rate × adherence when on a relevant drug class; baseline noise otherwise
- **NOT** causal effectiveness — synthetic data cannot establish causality

## Data Split Strategy

- **Patient-level split** (70 / 15 / 15) — no patient appears in multiple splits
- **Temporal ordering preserved** — features use only past data, labels use future data
- No random row shuffling across patients → **no temporal leakage**

## Quick Start

```bash
# 1. Install dependencies
cd ML
pip install -r requirements.txt

# 2. Generate synthetic dataset (1000 patients × 90 days × 9 metrics)
python generate_dataset.py                    # → data/{train,val,test}.csv
python generate_dataset.py --patients 2000    # or more

# 3. Train 3 models + export .mlmodel
python train_models.py                        # → models/*.mlmodel

# 4. Add to Xcode
#    Drag these into HMS_Team7 target:
#      models/HealthTrendClassifier.mlmodel
#      models/HealthRiskRegressor.mlmodel
#      models/MedAssociationRegressor.mlmodel
#      models/feature_names.json

# 5. Build in Xcode — MLInsightService auto-detects & loads them
```

## Swift Integration

`MLInsightService` uses a two-tier strategy:

1. **CoreML inference** — if all 3 `.mlmodel` files are in the bundle AND the feature vector has ≥ 14 data points AND the trend classifier's max class probability ≥ 0.55 (confidence threshold)
2. **Heuristic fallback** — the existing rule-based engine runs when models are absent, data is sparse, or model confidence is low

Risk predictions are **clamped** to [0, 1] and values above 0.85 trigger a "consult your doctor" recommendation rather than a bare probability.

## Feature Vector (35 dimensions after one-hot encoding)

| Feature | Description |
|---------|-------------|
| `metric_current` | Latest reading |
| `metric_avg_7d` | 7-day rolling mean |
| `metric_avg_30d` | 30-day rolling mean |
| `metric_std_7d` | 7-day standard deviation |
| `metric_pct_change_7d` | % change vs prior 7-day avg |
| `metric_pct_change_30d` | % change vs prior 30-day avg |
| `metric_min_7d` / `metric_max_7d` | 7-day extremes |
| `metric_distance_from_normal` | Signed distance from range midpoint (normalized) |
| `readings_count` | Data points in 30-day window |
| `medication_count` | Active medications |
| `med_<class>` × 6 | One-hot: antihypertensive, antidiabetic, beta_blocker, bronchodilator, analgesic, antibiotic |
| `med_days_since_start` | Days since primary medication started |
| `med_adherence_pct` | Adherence percentage 0–1 |
| `has_comorbidity_*` × 3 | diabetes, hypertension, cardiac |
| `metric_type_*` × 9 | One-hot for metric type |
| `age_bucket_*` × 4 | One-hot for age group |
