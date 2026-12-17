#!/usr/bin/env bash
# run_canaries_conn_reg.sh — leakage & group-awareness canary suite for
# connectivity_ml_reg.sh (regression connectivity pipeline; .mat input path).
# Closes Gap A of docs/sessions/session-20261210-k_deprecation_residuals_assessment.md
# (the 2D regression entries RG1-RG3 live in run_canaries.sh).
#
# Usage: bash data/leakage_canary/run_canaries_conn_reg.sh [OUT_ROOT]
#   OUT_ROOT defaults to a temp dir; subdirs are created here.
#
# Data design (see make_canaries_conn.R, canary 4):
#   canary_conn_reg_group.mat + annot_conn_reg.csv: 40 subjects x 4 slices,
#   continuous subject-level outcome y = per-subject random effect (sd 1) +
#   within-slice noise (sd 0.25); 16-bit binary subject fingerprint on edges
#   1:16, noise elsewhere. Honest group-aware final-CV RMSE ~1.03; a row-level
#   (leaking) fold assignment collapses RMSE toward the within-slice noise sd
#   (~0.25).
#   RG1R: CV-only, -l (nofs; isolates fold-assignment leakage).
#   RG2R: CV-only, -u (in-fold univariate + nested CV).
#   RG3R: regular mode (train/test split + group_aware_svm_cv).
#
# Measured final-CV RMSE (2026-12-10, e1071mc 1.7-19): RG1R=0.9773 RG2R=0.9288
# RG3R=1.0368 (honest level; sample y sd = 0.936). The first RG3R run failed
# with "Model is empty!" — root cause: e1071mc .svm_mc_group_folds_greedy
# empty-fold bug (fixed in e1071mc 1.7-19; see the 2026-12-10 session doc).
set -e
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
CAN="$REPO/data/leakage_canary"
OUT="${1:-/tmp/leakage_canary_conn_reg_runs}"
mkdir -p "$OUT"

cd "$REPO"

# regenerate the canaries (deterministic seed)
Rscript "$CAN/make_canaries_conn.R"

run_reg() { # $1=label $2=dir rest=flags (drives connectivity_ml_reg.sh)
  local label="$1" dir="$2"; shift 2
  mkdir -p "$OUT/$dir"
  echo "=== $label ==="
  bash connectivity_ml_reg.sh "$@" -o "$OUT/$dir" > "$OUT/${dir}_stdout.log" 2>&1
  echo "$label: exit=$?"
}

CONN_REG_COMMON="-a $CAN/canary_data/annot_conn_reg.csv -s sampleid -y score -n $CAN/canary_data/nodes_conn.csv -d node_id -r region"

run_reg RG1R_cvonly_nofs rg1r_cvonly_nofs \
  -i "$CAN/canary_data/canary_conn_reg_group.mat" $CONN_REG_COMMON -l -x
run_reg RG2R_cvonly_u rg2r_cvonly_u \
  -i "$CAN/canary_data/canary_conn_reg_group.mat" $CONN_REG_COMMON -u -x
run_reg RG3R_regular rg3r_regular \
  -i "$CAN/canary_data/canary_conn_reg_group.mat" $CONN_REG_COMMON

echo
echo "=== regression final-CV RMSE (honest level ~1.03; row-level leak ~0.25) ==="
for d in rg1r_cvonly_nofs rg2r_cvonly_u rg3r_regular; do
  f=$(ls "$OUT/$d/OUTPUT/"*_svm_results.txt 2>/dev/null | head -1)
  echo "--- $d"
  grep -E "Group-aware CV folds|per-fold CV RMSE|final CV RMSE|nested.cv.rmse" "$f" 2>/dev/null || echo "(no RMSE lines)"
done