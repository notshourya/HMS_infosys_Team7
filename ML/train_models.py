#!/usr/bin/env python3
"""
train_models.py  -  CoreML Model Training Pipeline
HMS Health Progression - Team 7

Trains 3 separate models:

    1. HealthTrendClassifier.mlmodel
       HistGradientBoosting classifier: improving / stable / needs_attention

    2. HealthRiskRegressor.mlmodel
       HistGradientBoosting regressor: P(exit normal in 7 days), 0-1

    3. MedAssociationRegressor.mlmodel
       HistGradientBoosting regressor: association score 0-1 (NOT causal)

Conversion path:
    sklearn HistGBT -> manual tree extraction -> CoreML TreeEnsemble spec
    Uses coremltools built-in TreeEnsembleClassifier / TreeEnsembleRegressor
    builders. No ONNX intermediate. Works with any coremltools >= 5.0.

Expected runtime: ~1-2 minutes total on Apple Silicon.

Requirements:
    pip3 install -r requirements.txt

Usage:
    python3 generate_dataset.py   # first
    python3 train_models.py       # this script
"""

import json
import time
import numpy as np
import pandas as pd
from pathlib import Path

from sklearn.ensemble import (
    HistGradientBoostingClassifier,
    HistGradientBoostingRegressor,
)
from sklearn.metrics import (
    classification_report,
    mean_squared_error,
    mean_absolute_error,
)

import coremltools as ct
from coremltools.models import datatypes
from coremltools.models.tree_ensemble import (
    TreeEnsembleClassifier,
    TreeEnsembleRegressor,
)

DATA_DIR   = Path(__file__).parent / "data"
OUTPUT_DIR = Path(__file__).parent / "models"

CATEGORICAL_COLS = ["metric_type", "age_bucket"]

TREND_COL  = "trend"
RISK_COL   = "risk_7d"
MED_COL    = "med_association"
DROP_COLS  = {"patient_id", "day", TREND_COL, RISK_COL, MED_COL}


# ----------------------------------------------------------------
# Data loading
# ----------------------------------------------------------------

def load_and_encode():
    """Load CSVs, one-hot-encode categoricals, return aligned frames."""
    train = pd.read_csv(DATA_DIR / "train.csv")
    val   = pd.read_csv(DATA_DIR / "val.csv")
    test  = pd.read_csv(DATA_DIR / "test.csv")

    combined = pd.concat([train, val, test], keys=["train", "val", "test"])
    combined = pd.get_dummies(
        combined, columns=CATEGORICAL_COLS, prefix=CATEGORICAL_COLS
    )

    t = combined.loc["train"].reset_index(drop=True)
    v = combined.loc["val"].reset_index(drop=True)
    s = combined.loc["test"].reset_index(drop=True)

    feature_cols = sorted([c for c in t.columns if c not in DROP_COLS])
    return t, v, s, feature_cols


# ----------------------------------------------------------------
# CoreML conversion helpers
# ----------------------------------------------------------------

def _add_trees(spec_builder, predictors, is_classifier=False):
    """Walk HistGBT internal trees and add every node to the CoreML spec."""
    tree_id = 0
    for _iteration, trees_in_iter in enumerate(predictors):
        for class_idx, tree_pred in enumerate(trees_in_iter):
            nodes = tree_pred.nodes
            for ni in range(len(nodes)):
                n = nodes[ni]
                if n["is_leaf"]:
                    if is_classifier:
                        spec_builder.add_leaf_node(
                            tree_id, ni,
                            {class_idx: float(n["value"])},
                        )
                    else:
                        spec_builder.add_leaf_node(
                            tree_id, ni,
                            {0: float(n["value"])},
                        )
                else:
                    spec_builder.add_branch_node(
                        tree_id, ni,
                        feature_index=int(n["feature_idx"]),
                        feature_value=float(n["num_threshold"]),
                        branch_mode="BranchOnValueLessThanEqual",
                        true_child_id=int(n["left"]),
                        false_child_id=int(n["right"]),
                        missing_value_tracks_true_child=bool(
                            n["missing_go_to_left"]
                        ),
                    )
            tree_id += 1
    return tree_id


def _clf_to_coreml(clf, n_features, description):
    """Convert HistGradientBoostingClassifier -> CoreML .mlmodel."""
    class_labels = [str(c) for c in clf.classes_]
    input_features = [("features", datatypes.Array(n_features))]
    spec_builder = TreeEnsembleClassifier(
        input_features, class_labels, "label",
    )

    baseline = clf._baseline_prediction.flatten().tolist()
    spec_builder.set_default_prediction_value(baseline)

    n_trees = _add_trees(spec_builder, clf._predictors, is_classifier=True)
    spec_builder.set_post_evaluation_transform("Classification_SoftMax")

    spec = spec_builder.spec
    spec.description.metadata.author = "HMS Team7"
    spec.description.metadata.shortDescription = description
    print(f"    {n_trees} trees extracted")
    return ct.models.MLModel(spec)


def _reg_to_coreml(reg, n_features, description):
    """Convert HistGradientBoostingRegressor -> CoreML .mlmodel."""
    input_features = [("features", datatypes.Array(n_features))]
    spec_builder = TreeEnsembleRegressor(input_features, "prediction")

    baseline = float(reg._baseline_prediction.flatten()[0])
    spec_builder.set_default_prediction_value(baseline)

    n_trees = _add_trees(spec_builder, reg._predictors, is_classifier=False)

    spec = spec_builder.spec
    spec.description.metadata.author = "HMS Team7"
    spec.description.metadata.shortDescription = description
    print(f"    {n_trees} trees extracted")
    return ct.models.MLModel(spec)


# ----------------------------------------------------------------
# Model 1: Trend Classifier
# ----------------------------------------------------------------

def train_trend(X_tr, y_tr, X_val, y_val, X_te, y_te, n_feat):
    print("\n" + "=" * 60)
    print("  1 / 3   HealthTrendClassifier  (HistGBT)")
    print("=" * 60)

    t0 = time.time()
    clf = HistGradientBoostingClassifier(
        max_iter=200,
        max_depth=5,
        learning_rate=0.1,
        min_samples_leaf=20,
        random_state=42,
    )
    clf.fit(X_tr, y_tr)
    print(f"  Training: {time.time() - t0:.1f}s")

    print("\nValidation:")
    print(classification_report(y_val, clf.predict(X_val), digits=3))
    print("Test:")
    print(classification_report(y_te, clf.predict(X_te), digits=3))

    t0 = time.time()
    cm = _clf_to_coreml(
        clf, n_feat,
        "Health-metric trend classifier (improving / stable / needs_attention). "
        "Trained on synthetic data. Decision-support only, not diagnosis.",
    )
    out = OUTPUT_DIR / "HealthTrendClassifier.mlmodel"
    cm.save(str(out))
    print(f"  Conversion: {time.time() - t0:.1f}s  ->  {out}")
    return clf


# ----------------------------------------------------------------
# Model 2: 7-Day Risk Regressor
# ----------------------------------------------------------------

def train_risk(X_tr, y_tr, X_val, y_val, X_te, y_te, n_feat):
    print("\n" + "=" * 60)
    print("  2 / 3   HealthRiskRegressor  (HistGBT)")
    print("=" * 60)

    t0 = time.time()
    reg = HistGradientBoostingRegressor(
        max_iter=200,
        max_depth=4,
        learning_rate=0.1,
        min_samples_leaf=20,
        random_state=42,
    )
    reg.fit(X_tr, y_tr)
    print(f"  Training: {time.time() - t0:.1f}s")

    v_pred = np.clip(reg.predict(X_val), 0, 1)
    t_pred = np.clip(reg.predict(X_te), 0, 1)
    print(
        f"\n  Val  MSE={mean_squared_error(y_val, v_pred):.4f}"
        f"  MAE={mean_absolute_error(y_val, v_pred):.4f}"
    )
    print(
        f"  Test MSE={mean_squared_error(y_te, t_pred):.4f}"
        f"  MAE={mean_absolute_error(y_te, t_pred):.4f}"
    )

    t0 = time.time()
    cm = _reg_to_coreml(
        reg, n_feat,
        "7-day probability of metric exiting normal range (0-1). "
        "Synthetic training data. Decision-support only.",
    )
    out = OUTPUT_DIR / "HealthRiskRegressor.mlmodel"
    cm.save(str(out))
    print(f"  Conversion: {time.time() - t0:.1f}s  ->  {out}")
    return reg


# ----------------------------------------------------------------
# Model 3: Med-Association Regressor
# ----------------------------------------------------------------

def train_med_assoc(X_tr, y_tr, X_val, y_val, X_te, y_te, n_feat):
    print("\n" + "=" * 60)
    print("  3 / 3   MedAssociationRegressor  (HistGBT)")
    print("=" * 60)

    t0 = time.time()
    reg = HistGradientBoostingRegressor(
        max_iter=150,
        max_depth=4,
        learning_rate=0.1,
        min_samples_leaf=25,
        random_state=42,
    )
    reg.fit(X_tr, y_tr)
    print(f"  Training: {time.time() - t0:.1f}s")

    v_pred = np.clip(reg.predict(X_val), 0, 1)
    t_pred = np.clip(reg.predict(X_te), 0, 1)
    print(
        f"\n  Val  MSE={mean_squared_error(y_val, v_pred):.4f}"
        f"  MAE={mean_absolute_error(y_val, v_pred):.4f}"
    )
    print(
        f"  Test MSE={mean_squared_error(y_te, t_pred):.4f}"
        f"  MAE={mean_absolute_error(y_te, t_pred):.4f}"
    )

    t0 = time.time()
    cm = _reg_to_coreml(
        reg, n_feat,
        "Medication-health metric association score (0-1). "
        "Statistical association, NOT causal effectiveness. "
        "Synthetic training data. Decision-support only.",
    )
    out = OUTPUT_DIR / "MedAssociationRegressor.mlmodel"
    cm.save(str(out))
    print(f"  Conversion: {time.time() - t0:.1f}s  ->  {out}")
    return reg


# ----------------------------------------------------------------
# Main
# ----------------------------------------------------------------

def main():
    wall_start = time.time()
    print("Loading data ...")
    train_df, val_df, test_df, feat_cols = load_and_encode()
    n_feat = len(feat_cols)
    print(f"  Features: {n_feat}")
    print(f"  Train={len(train_df):,}  Val={len(val_df):,}  Test={len(test_df):,}")

    X_tr = train_df[feat_cols].values.astype(np.float32)
    X_val = val_df[feat_cols].values.astype(np.float32)
    X_te = test_df[feat_cols].values.astype(np.float32)

    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    train_trend(
        X_tr, train_df[TREND_COL],
        X_val, val_df[TREND_COL],
        X_te, test_df[TREND_COL],
        n_feat,
    )
    train_risk(
        X_tr, train_df[RISK_COL],
        X_val, val_df[RISK_COL],
        X_te, test_df[RISK_COL],
        n_feat,
    )
    train_med_assoc(
        X_tr, train_df[MED_COL],
        X_val, val_df[MED_COL],
        X_te, test_df[MED_COL],
        n_feat,
    )

    with open(OUTPUT_DIR / "feature_names.json", "w") as f:
        json.dump(feat_cols, f, indent=2)

    total = time.time() - wall_start
    print(f"\n{'=' * 60}")
    print(f"  All 3 models trained and exported  ({total:.0f}s total)")
    print(f"  Output: {OUTPUT_DIR.resolve()}")
    print(f"{'=' * 60}")
    print("\nNext steps:")
    print("  1.  Drag the 3 .mlmodel files into Xcode (HMS_Team7 target)")
    print("  2.  Also add models/feature_names.json to the target")
    print("  3.  Build -- Xcode auto-compiles .mlmodel -> .mlmodelc")
    print("  4.  MLInsightService loads them at runtime for inference")


if __name__ == "__main__":
    main()
