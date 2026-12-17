#!/usr/bin/env bash
# run_predict_smoke.sh — Phase 1 prediction-path smoke suite (scenarios P0-P5).
#
# Usage: bash data/leakage_canary/run_predict_smoke.sh [OUT_ROOT] [SCENARIOS...]
#   OUT_ROOT  defaults to /tmp/predict_smoke_runs
#   SCENARIOS space-separated subset of P0 P1 P2 P3 P4 P5, or "all" (default).
#
# What it checks (Phase 1 fix plan, docs/sessions/
# session-20261215-phase1_prediction_path_fix_plan.md §5):
#   P1. regular FS train -> predict, DEFAULT -o from a scratch repo copy
#       (exercises R-H1 setwd/path resolution and S-C1 dir creation).
#   P2. regular -l (nofs) train -> predict (exercises R-C1: model artifact
#       + false-success guard).
#   P3. connectivity_ml.sh -l train -> connectivity_predict.sh with a fresh
#       -o (exercises S-C2, S-C1, S-H1).
#   P4. single-feature csv, FS mode, regular and -x train (exercises R-H2,
#       M-F7: no fscount_plot crash, model RData written).
#   P5. broken model paths (nonexistent path; loadable model missing svm_m):
#       must exit nonzero with a real error and NEVER print the false-success
#       "Pie charts" banner (R-C1 false-success guard regression).
#   P0. predict with a fresh NON-EXISTENT -o dir (exercises S-C2 source-time
#       death, S-L10 mkdir slice, S-C1 PREDICTION dirs). Requires P1's model.
#
# Dependencies: P0 and P5 require models produced by P1 / P2 respectively.
# In "all" mode scenarios run in dependency order: P1 P2 P3 P4 P5 P0.
#
# Conventions follow run_canaries.sh: pre-created subdirs, per-scenario
# stdout logs under OUT_ROOT. Unlike run_canaries.sh this harness does NOT
# use `set -e`: it must collect a PASS/FAIL verdict per scenario and exit
# nonzero if any requested scenario fails.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
CAN="$REPO/data/leakage_canary"
OUT="${1:-/tmp/predict_smoke_runs}"
if [ $# -gt 0 ]; then shift; fi
SCENARIOS="${*:-all}"
mkdir -p "$OUT"

PASS_COUNT=0
FAIL_COUNT=0
FAIL_LIST=""

pass() { echo "PASS $1"; PASS_COUNT=$((PASS_COUNT + 1)); }
fail() { echo "FAIL $1: $2"; FAIL_COUNT=$((FAIL_COUNT + 1)); FAIL_LIST="$FAIL_LIST $1"; }

want() { # $1=scenario id -> 0 if requested
  case " $SCENARIOS all" in *" $1"*) return 0;; *) return 1;; esac
}

ensure_subset() { # 3-row unlabeled prediction input (sampleid + features, NO group column,
                 # DISTINCT subjectids - pred_classif.R uses sampleid as rownames);
                 # P1 creates it, others reuse it. NOTE: pred_dat_process_2d.R treats every
                 # non-sampleid column as a feature; a character group column would crash
                 # apply_dat_transform (unassigned defect, recorded in the Phase 1 addendum).
  if [ ! -f "$OUT/p1_subset3.csv" ]; then
    Rscript -e 'd <- read.csv("'"$CAN"'/canary_data/canary_group.csv");
                d <- d[!duplicated(d$subjectid), ];
                d <- d[, setdiff(names(d), "groupid")][1:3, , drop = FALSE];
                write.csv(d, "'"$OUT"'/p1_subset3.csv", row.names = FALSE)' \
      || { echo "Rscript subset generation failed" >&2; return 1; }
  fi
}

# ---------------------------------------------------------------------------
# P1: regular FS train -> predict with default -o (scratch repo copy)
# ---------------------------------------------------------------------------
p1() {
  local dir="$OUT/p1"
  local srepo="$OUT/p1_repo"
  mkdir -p "$dir"
  echo "=== P1: regular FS train -> predict, default -o (scratch repo) ==="
  # scratch copy of the repo so the default `-o .` flow writes into the copy
  rsync -a --exclude '.git' "$REPO/" "$srepo/" || { fail P1 "rsync failed"; return; }
  ensure_subset
  (
    cd "$srepo" || exit 1
    bash train_class.sh -i "$CAN/canary_data/canary_group.csv" -s subjectid -g groupid \
      -c "TC-HC" -m "$CAN/canary_data/config_linear"
  ) > "$OUT/p1_train_stdout.log" 2>&1
  local train_rc=$?
  local model="$srepo/OUTPUT/canary_group_final_svm_model.Rdata"
  if [ $train_rc -ne 0 ] || [ ! -f "$model" ]; then
    fail P1 "regular FS train failed (rc=$train_rc, model present: $([ -f "$model" ] && echo yes || echo no)); see $OUT/p1_train_stdout.log"
    return
  fi
  (
    cd "$srepo" || exit 1
    bash predict_class.sh -i "$OUT/p1_subset3.csv" -s subjectid -b "$model"
  ) > "$OUT/p1_predict_stdout.log" 2>&1
  local pred_rc=$?
  local ok=1
  [ $pred_rc -eq 0 ] || ok=0
  [ -f "$srepo/PREDICTION/p1_subset3_2D.csv" ] || ok=0
  [ -f "$srepo/PREDICTION/data_subset.csv" ] || ok=0
  # false-success guard: the "Pie charts" banner must come with actual files
  if grep -q "Pie charts" "$OUT/p1_predict_stdout.log" && [ ! -f "$srepo/PREDICTION/data_subset.csv" ]; then ok=0; fi
  # at least one pie-chart pdf
  if ! ls "$srepo"/PREDICTION/*.pdf >/dev/null 2>&1; then ok=0; fi
  if [ $ok -eq 1 ]; then
    pass P1
  else
    fail P1 "predict rc=$pred_rc; data_subset.csv: $([ -f "$srepo/PREDICTION/data_subset.csv" ] && echo yes || echo no); pdfs: $(ls "$srepo"/PREDICTION/*.pdf 2>/dev/null | wc -l | tr -d ' '); see $OUT/p1_predict_stdout.log"
  fi
}

# ---------------------------------------------------------------------------
# P2: regular -l (nofs) train -> predict (R-C1)
# ---------------------------------------------------------------------------
p2() {
  local dir="$OUT/p2"
  local pdir="$OUT/p2_pred"
  mkdir -p "$dir" "$pdir"
  echo "=== P2: regular -l (nofs) train -> predict ==="
  ensure_subset
  (
    cd "$REPO" || exit 1
    bash train_class.sh -i "$CAN/canary_data/canary_group.csv" -s subjectid -g groupid \
      -c "TC-HC" -l -m "$CAN/canary_data/config_linear" -o "$dir"
  ) > "$OUT/p2_train_stdout.log" 2>&1
  local train_rc=$?
  local model="$dir/OUTPUT/nofs_canary_group_final_svm_model.Rdata"
  if [ $train_rc -ne 0 ] || [ ! -f "$model" ]; then
    fail P2 "nofs train failed (rc=$train_rc, model present: $([ -f "$model" ] && echo yes || echo no)); see $OUT/p2_train_stdout.log"
    return
  fi
  (
    cd "$REPO" || exit 1
    bash predict_class.sh -i "$OUT/p1_subset3.csv" -s subjectid -b "$model" -o "$pdir"
  ) > "$OUT/p2_predict_stdout.log" 2>&1
  local pred_rc=$?
  if [ $pred_rc -eq 0 ] && [ -f "$pdir/PREDICTION/data_subset.csv" ]; then
    pass P2
  else
    fail P2 "predict rc=$pred_rc; data_subset.csv: $([ -f "$pdir/PREDICTION/data_subset.csv" ] && echo yes || echo no); see $OUT/p2_predict_stdout.log"
  fi
}

# ---------------------------------------------------------------------------
# P3: connectivity train -l -> connectivity predict, fresh -o (S-C2/S-C1/S-H1)
# ---------------------------------------------------------------------------
p3() {
  local dir="$OUT/p3"
  local pdir="$OUT/p3_pred"   # intentionally NOT pre-created: fresh -o
  mkdir -p "$dir"
  echo "=== P3: connectivity_ml.sh -l train -> connectivity_predict.sh (fresh -o) ==="
  (
    cd "$REPO" || exit 1
    bash connectivity_ml.sh -i "$CAN/canary_data/canary_conn_transform.mat" \
      -a "$CAN/canary_data/annot_conn.csv" -s sampleid -g groupid \
      -n "$CAN/canary_data/nodes_conn.csv" -d node_id -r region -c "TC-HC" \
      -l -o "$dir"
  ) > "$OUT/p3_train_stdout.log" 2>&1
  local train_rc=$?
  local model="$dir/OUTPUT/nofs_canary_conn_transform_final_svm_model.Rdata"
  if [ $train_rc -ne 0 ] || [ ! -f "$model" ]; then
    fail P3 "conn train failed (rc=$train_rc, model present: $([ -f "$model" ] && echo yes || echo no)); see $OUT/p3_train_stdout.log"
    return
  fi
  (
    cd "$REPO" || exit 1
    # pred_classif.R uses sampleid as rownames: derive a unique-id annotation
    # (the canary annot repeats subject ids across slices; repeated-sampleid
    # pred input is an unassigned defect, recorded in the Phase 1 addendum)
    Rscript -e 'a <- read.csv("'"$CAN"'/canary_data/annot_conn.csv"); a$sampleid <- seq_len(nrow(a)); write.csv(a, "'"$OUT"'/p3_annot_unique.csv", row.names = FALSE)'
    bash connectivity_predict.sh -i "$CAN/canary_data/canary_conn_transform.mat" \
      -a "$OUT/p3_annot_unique.csv" -s sampleid -b "$model" -o "$pdir"
  ) > "$OUT/p3_predict_stdout.log" 2>&1
  local pred_rc=$?
  if [ $pred_rc -eq 0 ] && [ -f "$pdir/PREDICTION/data_subset.csv" ]; then
    pass P3
  else
    fail P3 "conn predict rc=$pred_rc; fresh -o dir created: $([ -d "$pdir" ] && echo yes || echo no); data_subset.csv: $([ -f "$pdir/PREDICTION/data_subset.csv" ] && echo yes || echo no); see $OUT/p3_predict_stdout.log"
  fi
}

# ---------------------------------------------------------------------------
# P4: single-feature csv, FS mode, regular and -x (R-H2, M-F7)
# ---------------------------------------------------------------------------
p4() {
  local rdir="$OUT/p4_reg"
  local xdir="$OUT/p4_cvonly"
  mkdir -p "$rdir" "$xdir"
  echo "=== P4: single-feature csv, FS mode, regular and -x train ==="
  local csv="$CAN/canary_data/canary_single_feature.csv"
  local ok=1 reason=""
  (
    cd "$REPO" || exit 1
    bash train_class.sh -i "$csv" -s subjectid -g groupid -c "TC-HC" -o "$rdir"
  ) > "$OUT/p4_reg_train_stdout.log" 2>&1
  local rc1=$?
  local m1="$rdir/OUTPUT/canary_single_feature_final_svm_model.Rdata"
  if [ $rc1 -ne 0 ] || [ ! -f "$m1" ]; then
    ok=0; reason="regular FS train rc=$rc1 model:$([ -f "$m1" ] && echo yes || echo no)"
  fi
  (
    cd "$REPO" || exit 1
    bash train_class.sh -i "$csv" -s subjectid -g groupid -c "TC-HC" -x -o "$xdir"
  ) > "$OUT/p4_cvonly_train_stdout.log" 2>&1
  local rc2=$?
  local m2="$xdir/OUTPUT/cv_only_canary_single_feature_final_svm_model.Rdata"
  if [ $rc2 -ne 0 ] || [ ! -f "$m2" ]; then
    ok=0; reason="$reason; -x FS train rc=$rc2 model:$([ -f "$m2" ] && echo yes || echo no)"
  fi
  if [ $ok -eq 1 ]; then
    pass P4
  else
    fail P4 "$reason; see $OUT/p4_reg_train_stdout.log and $OUT/p4_cvonly_train_stdout.log"
  fi
}

# ---------------------------------------------------------------------------
# P5: broken model paths -> must fail loudly, never the false-success banner
#   P5a: nonexistent model path (roadmap acceptance gate clause (e))
#   P5b: loadable model with svm_m removed -> pred_classif.R crashes at the
#        inference step; regression test for the R-C1 false-success guard.
#        (A legacy model missing only svm_rf_selected_features is NOT used:
#        post-1b it succeeds via the warned fallback, by design.)
# ---------------------------------------------------------------------------
p5() {
  echo "=== P5: broken model paths -> nonzero exit, no false-success banner ==="
  local ok=1 reason=""
  local pdir="$OUT/p5"
  mkdir -p "$pdir"
  ensure_subset

  # --- P5a: nonexistent model path ---
  (
    cd "$REPO" || exit 1
    bash predict_class.sh -i "$OUT/p1_subset3.csv" -s subjectid \
      -b "$OUT/p5_nonexistent_model.Rdata" -o "$pdir"
  ) > "$OUT/p5a_predict_stdout.log" 2>&1
  local rc_a=$?
  if [ $rc_a -eq 0 ]; then ok=0; reason="P5a: exit was 0"; fi
  if grep -q "Pie charts" "$OUT/p5a_predict_stdout.log"; then ok=0; reason="$reason; P5a: false-success banner present"; fi
  if ! grep -qi "error" "$OUT/p5a_predict_stdout.log"; then ok=0; reason="$reason; P5a: no real error message"; fi

  # --- P5b: model with svm_m removed (inference-step crash) ---
  local src="$OUT/p2/OUTPUT/nofs_canary_group_final_svm_model.Rdata"
  if [ ! -f "$src" ]; then
    src="$OUT/p1_repo/OUTPUT/canary_group_final_svm_model.Rdata"
  fi
  if [ ! -f "$src" ]; then
    fail P5 "no model RData found for P5b (requires P1 or P2 to have run first)"
    return
  fi
  Rscript -e "load('$src'); rm(svm_m); save(list = ls(), file = '$OUT/p5_no_svm_m_model.Rdata')" \
    > "$OUT/p5_setup.log" 2>&1 || { fail P5 "P5b model construction failed; see $OUT/p5_setup.log"; return; }
  (
    cd "$REPO" || exit 1
    bash predict_class.sh -i "$OUT/p1_subset3.csv" -s subjectid \
      -b "$OUT/p5_no_svm_m_model.Rdata" -o "$pdir"
  ) > "$OUT/p5b_predict_stdout.log" 2>&1
  local rc_b=$?
  if [ $rc_b -eq 0 ]; then ok=0; reason="$reason; P5b: exit was 0 (false success)"; fi
  if grep -q "Pie charts" "$OUT/p5b_predict_stdout.log"; then ok=0; reason="$reason; P5b: false-success banner present"; fi
  if ! grep -qi "error" "$OUT/p5b_predict_stdout.log" "$pdir"/PREDICTION_LOG/*.log 2>/dev/null; then
    ok=0; reason="$reason; P5b: no real error message found"
  fi

  if [ $ok -eq 1 ]; then
    pass P5
  else
    fail P5 "$reason; see $OUT/p5a_predict_stdout.log and $OUT/p5b_predict_stdout.log"
  fi
}

# ---------------------------------------------------------------------------
# P0: predict with a fresh nonexistent -o (S-C2, S-C1, S-L10 slice)
# Requires P1's FS model.
# ---------------------------------------------------------------------------
p0() {
  echo "=== P0: predict with fresh nonexistent -o dir ==="
  local model="$OUT/p1_repo/OUTPUT/canary_group_final_svm_model.Rdata"
  if [ ! -f "$model" ]; then
    fail P0 "no model RData found (requires P1 to have run first)"
    return
  fi
  local pdir="$OUT/p0_fresh"   # intentionally NOT pre-created: fresh -o
  rm -rf "$pdir"
  ensure_subset
  (
    cd "$OUT/p1_repo" || exit 1
    bash predict_class.sh -i "$OUT/p1_subset3.csv" -s subjectid -b "$model" -o "$pdir"
  ) > "$OUT/p0_predict_stdout.log" 2>&1
  local pred_rc=$?
  local ok=1 reason=""
  if [ ! -d "$pdir" ]; then ok=0; reason="fresh -o dir was not created (S-L10 fallback?)"; fi
  if [ $pred_rc -ne 0 ]; then ok=0; reason="$reason; predict rc=$pred_rc"; fi
  if grep -rq "syntax error" "$OUT/p0_predict_stdout.log" "$pdir"/LOG/*.log 2>/dev/null; then
    ok=0; reason="$reason; 'syntax error' in logs (S-C2?)"
  fi
  if grep -q "PREDICTION_LOG: No such file or directory" "$OUT/p0_predict_stdout.log" 2>/dev/null; then
    ok=0; reason="$reason; PREDICTION_LOG missing (S-C1?)"
  fi
  if [ ! -d "$pdir/PREDICTION" ] || [ ! -d "$pdir/PREDICTION_LOG" ]; then
    ok=0; reason="$reason; PREDICTION/PREDICTION_LOG dirs missing (S-C1?)"
  fi
  if [ ! -f "$pdir/PREDICTION/data_subset.csv" ]; then
    ok=0; reason="$reason; data_subset.csv missing"
  fi
  if [ $ok -eq 1 ]; then
    pass P0
  else
    fail P0 "$reason; see $OUT/p0_predict_stdout.log"
  fi
}

# ---------------------------------------------------------------------------
# driver
# ---------------------------------------------------------------------------
cd "$REPO"
if [ "$SCENARIOS" = "all" ]; then
  ORDER="P1 P2 P3 P4 P5 P0"   # dependency order: P0 needs P1, P5 needs P2
else
  ORDER="$SCENARIOS"
fi
for s in $ORDER; do
  case "$s" in
    P0) p0 ;;
    P1) p1 ;;
    P2) p2 ;;
    P3) p3 ;;
    P4) p4 ;;
    P5) p5 ;;
    *) echo "Unknown scenario: $s (expected P0-P5 or 'all')"; exit 2 ;;
  esac
done

echo
echo "=== summary ==="
echo "passed: $PASS_COUNT  failed: $FAIL_COUNT${FAIL_LIST:+  (failed:$FAIL_LIST)}"
if [ $FAIL_COUNT -gt 0 ]; then
  exit 1
fi
exit 0