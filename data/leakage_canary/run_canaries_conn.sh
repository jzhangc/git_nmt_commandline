#!/usr/bin/env bash
# run_canaries_conn.sh — leakage & group-awareness canary suite for connectivity_ml.sh.
#
# Usage: bash data/leakage_canary/run_canaries_conn.sh [OUT_ROOT]
#   OUT_ROOT defaults to a temp dir; subdirs are created here.
#
# What it checks (see make_canaries_conn.R for the data design):
#   G1. canary_conn_group.mat (16-bit subject fingerprint + weak signal),
#       CV-only, FS on -> nested CV AUC must be at the honest signal level
#       (~0.6-0.75). A row-level (non-group-aware) nested CV scores ~1.0 here.
#   T1. canary_conn_transform.mat, regular mode, -l -> dat_transform_param
#       must equal the TRAINING-ONLY fit (verify_transform_fit.R).
#   T2. canary_conn_transform.mat, CV-only mode, -l -> dat_transform_param
#       must equal the WHOLE-DATASET fit (final model trains on all data;
#       the nested/final CV estimates use per-fold fits internally).
#   U1. canary_conn_uk.mat (smooth subject-index fingerprint + 8 signals +
#       111 noise), CV-only, -k -> univariate screening runs in-fold on the
#       full _2D.csv: the run must complete, the nested CV AUC must be at the
#       honest signal level (~0.8-0.9), never ~1.0, and the F_subj edge (edge
#       1 = "1_2") must not be among the selected features. NOTE: uses
#       config_uk (smaller RF trees) to keep runtime reasonable; leakage
#       semantics are unchanged.
#   U2. canary_conn_group.mat, CV-only, -u (the R5 / D1 case): post-fix the
#       run must complete (exit 0), the nested-CV AUC must be at the honest
#       signal level (~0.5-0.75, definitely NOT ~1.0: the group canary
#       fingerprint is subject-level, so group-aware CV must not see it),
#       and the model RData must be saved. Pre-fix behavior was `fs_failure`
#       ("No statistically significant features found"), which is the
#       regression signal if it reappears. Uses the default config (ntree
#       501); expected runtime ~2-4 min.
set -e
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
CAN="$REPO/data/leakage_canary"
OUT="${1:-/tmp/leakage_canary_conn_runs}"
mkdir -p "$OUT"

cd "$REPO"

# regenerate the canaries (deterministic seed)
Rscript "$CAN/make_canaries_conn.R"

run() { # $1=label $2=dir rest=flags
  local label="$1" dir="$2"; shift 2
  mkdir -p "$OUT/$dir"
  echo "=== $label ==="
  bash connectivity_ml.sh "$@" -o "$OUT/$dir" > "$OUT/${dir}_stdout.log" 2>&1
  echo "$label: exit=$?"
}

CONN_COMMON="-a $CAN/canary_data/annot_conn.csv -s sampleid -g groupid -n $CAN/canary_data/nodes_conn.csv -d node_id -r region -c TC-HC"

run G1_cvonly_fs g1_cvonly_fs \
  -i "$CAN/canary_data/canary_conn_group.mat" $CONN_COMMON -x
run T1_transform_regular t1_transform_reg \
  -i "$CAN/canary_data/canary_conn_transform.mat" $CONN_COMMON -l
run T2_transform_cvonly t2_transform_cv \
  -i "$CAN/canary_data/canary_conn_transform.mat" $CONN_COMMON -l -x
run U1_cvonly_k u1_cvonly_k \
  -i "$CAN/canary_data/canary_conn_uk.mat" $CONN_COMMON -k -x \
  -m "$CAN/canary_data/config_uk"
run U2_cvonly_u u2_cvonly_u \
  -i "$CAN/canary_data/canary_conn_group.mat" $CONN_COMMON -u -x

echo
echo "=== transform fit verification ==="
Rscript "$CAN/verify_transform_fit.R" "$OUT/t1_transform_reg/OUTPUT" canary_conn_transform regular
Rscript "$CAN/verify_transform_fit.R" "$OUT/t2_transform_cv/OUTPUT" canary_conn_transform cvonly

echo
echo "=== AUC summaries (honest signal level ~0.6-0.75; row-level leak ~1.0) ==="
for d in g1_cvonly_fs t1_transform_reg t2_transform_cv u1_cvonly_k u2_cvonly_u; do
  f=$(ls "$OUT/$d/OUTPUT/"*_svm_results.txt 2>/dev/null | head -1)
  echo "--- $d"
  grep -E "AUC\(mean\)" "$f" 2>/dev/null || echo "(no AUC lines)"
done

echo
echo "=== U1 selected features (F_subj edge 1_2 must be ABSENT) ==="
f=$(ls "$OUT/u1_cvonly_k/OUTPUT/"*_svm_results.txt 2>/dev/null | head -1)
grep -A5 -i "selected" "$f" 2>/dev/null | head -20 || echo "(no selected-features lines)"
