#!/usr/bin/env bash
# run_predict_smoke.sh — Phase 1 prediction-path smoke suite (scenarios P0-P5)
# extended by the Phase 3 prediction-correctness canaries (PC1-PC6).
#
# Usage: bash data/leakage_canary/run_predict_smoke.sh [OUT_ROOT] [SCENARIOS...]
#   OUT_ROOT  defaults to /tmp/predict_smoke_runs
#   SCENARIOS space-separated subset of P0 P1 P2 P3 P4 P5 PC1 PC2 PC3 PC4 PC5
#   PC6, or "all" (default).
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
# Phase 3 canaries (docs/sessions/session-20261218-phase3_prediction_path_
# correctness_fix_plan.md §5):
#   PC1. permuted-feature-order predict yields the identical data_subset.csv
#       (R-M11); PC1b: single-feature model predict works (N-P3-1).
#       Requires P1's FS model (PC1b requires P4's single-feature model).
#   PC2. transform-provenance enforcement (M-F10/R-M14): model without
#       dat_transform_param must fail loudly unless allow_untransformed_pred
#       =TRUE; healthy model unchanged. Requires P1's model.
#   PC3. connectivity_predict.sh without -a -> mandatory-flag error (S-H2).
#   PC4. pred CLI hygiene (S-L4/S-M1): -p validation, wrong -s column banner.
#       Requires P1's model.
#   PC5. merge_rdata failure aborts instead of printing "Done!" (S-M8).
#       Requires P1's model.
#   PC6. contrast sentinel quits in input_dat_process_2d.R (R-L1/B-N4).
#
# Dependencies: P0, P5, PC1, PC2, PC4, PC5 require models produced by P1 /
# P2 / P4. In "all" mode scenarios run in dependency order:
# P1 P2 P3 P4 P5 P0 PC1 PC2 PC3 PC4 PC5 PC6.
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
# PC1: permuted feature order -> identical predictions (R-M11, N-P3-1)
#   PC1:  permute p1_subset3.csv feature columns (sampleid stays first, fixed
#         reverse permutation); predict both orders; data_subset.csv must be
#         byte-identical (reindex-by-model-order makes CSV order irrelevant).
#   PC1b: 3-row single-feature input vs P4's single-feature model must
#         predict successfully (pre-fix: drop-to-vector crash, N-P3-1).
# ---------------------------------------------------------------------------
pc1() {
  echo "=== PC1: permuted feature order / single-feature predict ==="
  local model="$OUT/p1_repo/OUTPUT/canary_group_final_svm_model.Rdata"
  if [ ! -f "$model" ]; then
    fail PC1 "no P1 model RData found (requires P1 to have run first)"
    return
  fi
  ensure_subset
  local ok=1 reason=""

  # --- PC1: original vs permuted column order ---
  local perm_csv="$OUT/p1_subset3_perm.csv"
  Rscript -e 'd <- read.csv("'"$OUT"'/p1_subset3.csv");
              idx <- c(1L, length(d):2L);   # sampleid first, features reversed
              write.csv(d[, idx], "'"$perm_csv"'", row.names = FALSE)' \
    || { fail PC1 "permuted CSV generation failed"; return; }
  local odir="$OUT/pc1_orig" pdir="$OUT/pc1_perm"
  mkdir -p "$odir" "$pdir"
  (
    cd "$REPO" || exit 1
    bash predict_class.sh -i "$OUT/p1_subset3.csv" -s subjectid -b "$model" -o "$odir"
  ) > "$OUT/pc1_orig_predict_stdout.log" 2>&1
  local rc_o=$?
  (
    cd "$REPO" || exit 1
    bash predict_class.sh -i "$perm_csv" -s subjectid -b "$model" -o "$pdir"
  ) > "$OUT/pc1_perm_predict_stdout.log" 2>&1
  local rc_p=$?
  if [ $rc_o -ne 0 ] || [ $rc_p -ne 0 ]; then
    ok=0; reason="predict rc original=$rc_o permuted=$rc_p"
  elif ! diff -q "$odir/PREDICTION/data_subset.csv" "$pdir/PREDICTION/data_subset.csv" >/dev/null 2>&1; then
    ok=0; reason="permuted-run data_subset.csv differs from original-order run (feature order leaked from CSV)"
  fi

  # --- PC1b: single-feature model predict (N-P3-1) ---
  local m4="$OUT/p4_reg/OUTPUT/canary_single_feature_final_svm_model.Rdata"
  if [ -f "$m4" ]; then
    local sf_csv="$OUT/pc1b_single_feature_3row.csv" sfdir="$OUT/pc1b"
    mkdir -p "$sfdir"
    Rscript -e 'd <- read.csv("'"$CAN"'/canary_data/canary_single_feature.csv");
                d <- d[!duplicated(d$subjectid), ][1:3, c("subjectid", "F_sig"), drop = FALSE];
                write.csv(d, "'"$sf_csv"'", row.names = FALSE)' \
      || { ok=0; reason="$reason; PC1b input generation failed"; }
    (
      cd "$REPO" || exit 1
      bash predict_class.sh -i "$sf_csv" -s subjectid -b "$m4" -o "$sfdir"
    ) > "$OUT/pc1b_predict_stdout.log" 2>&1
    local rc_b=$?
    if [ $rc_b -ne 0 ] || [ ! -f "$sfdir/PREDICTION/data_subset.csv" ]; then
      ok=0; reason="$reason; PC1b single-feature predict rc=$rc_b"
    fi
  else
    ok=0; reason="$reason; PC1b skipped: no P4 single-feature model (requires P4)"
  fi

  if [ $ok -eq 1 ]; then
    pass PC1
  else
    fail PC1 "$reason; see $OUT/pc1_orig_predict_stdout.log, $OUT/pc1_perm_predict_stdout.log, $OUT/pc1b_predict_stdout.log"
  fi
}

# ---------------------------------------------------------------------------
# PC2: transform provenance enforcement (M-F10, R-M14, decision D1)
#   (a) dat_transform_param removed, DAT_PROCESS_CONFIG kept -> loud error
#   (a-opt) same + allow_untransformed_pred=TRUE -> warned proceed, exit 0
#   (b) both objects removed (config absent -> unverifiable) -> loud error
#   (c) untouched model (control) -> exit 0, unchanged happy path
# ---------------------------------------------------------------------------
pc2() {
  echo "=== PC2: transform provenance enforcement ==="
  local src="$OUT/p1_repo/OUTPUT/canary_group_final_svm_model.Rdata"
  if [ ! -f "$src" ]; then
    fail PC2 "no P1 model RData found (requires P1 to have run first)"
    return
  fi
  ensure_subset
  local ok=1 reason=""
  local m_a="$OUT/pc2a_model.Rdata" m_b="$OUT/pc2b_model.Rdata" m_c="$OUT/pc2c_model.Rdata"
  Rscript -e "load('$src');
              rm(dat_transform_param); save(list = ls(), file = '$m_a');
              rm(DAT_PROCESS_CONFIG); save(list = ls(), file = '$m_b');
              load('$src'); save(list = ls(), file = '$m_c')" \
    > "$OUT/pc2_setup.log" 2>&1 || { fail PC2 "model variant construction failed; see $OUT/pc2_setup.log"; return; }
  # config exercising the opt-out (extra/missing vars are tolerated on both
  # sides of 3e/3b: pre-fix, the old center-scale var is missing -> defaults
  # warn and proceed)
  cat > "$OUT/pc2_config_optout" <<EOF
cpu_cluster="PSOCK"
probability_method="softmax"
pie_width=170
pie_height=150
allow_untransformed_pred=TRUE
EOF

  local vdir; vdir="$OUT/pc2a"; mkdir -p "$vdir"
  (
    cd "$REPO" || exit 1
    bash predict_class.sh -i "$OUT/p1_subset3.csv" -s subjectid -b "$m_a" -o "$vdir"
  ) > "$OUT/pc2a_predict_stdout.log" 2>&1
  local rc_a=$?
  if [ $rc_a -eq 0 ]; then ok=0; reason="PC2a: exit was 0 (silent skip, wrong numbers)"
  elif ! grep -rq "carries no dat_transform_param" "$vdir"/PREDICTION_LOG/*.log "$OUT/pc2a_predict_stdout.log" 2>/dev/null; then
    ok=0; reason="PC2a: provenance error message absent"
  fi

  # (a-opt): opt-out config -> exit 0 + loud warning in PREDICTION_LOG
  local vdir2="$OUT/pc2a_optout"; mkdir -p "$vdir2"
  (
    cd "$REPO" || exit 1
    bash predict_class.sh -i "$OUT/p1_subset3.csv" -s subjectid -b "$m_a" \
      -m "$OUT/pc2_config_optout" -o "$vdir2"
  ) > "$OUT/pc2a_optout_predict_stdout.log" 2>&1
  local rc_ao=$?
  if [ $rc_ao -ne 0 ]; then ok=0; reason="$reason; PC2a-opt: exit was $rc_ao with allow_untransformed_pred=TRUE"
  # review M2: grep the R warning's distinctive fragment in PREDICTION_LOG
  # only; pred_config_init.sh echoes "allow_untransformed_pred=..." to stdout,
  # so grepping the stdout log (or the variable name) could pass for the
  # wrong reason
  elif ! grep -q "proceeding WITHOUT the training transform" "$vdir2"/PREDICTION_LOG/*.log 2>/dev/null; then
    ok=0; reason="$reason; PC2a-opt: opt-out warning absent"
  fi

  # (b): both objects removed -> unverifiable provenance -> loud error
  local vdir3="$OUT/pc2b"; mkdir -p "$vdir3"
  (
    cd "$REPO" || exit 1
    bash predict_class.sh -i "$OUT/p1_subset3.csv" -s subjectid -b "$m_b" -o "$vdir3"
  ) > "$OUT/pc2b_predict_stdout.log" 2>&1
  local rc_b=$?
  if [ $rc_b -eq 0 ]; then ok=0; reason="$reason; PC2b: exit was 0 (unverifiable provenance accepted)"
  elif ! grep -rq "carries no dat_transform_param" "$vdir3"/PREDICTION_LOG/*.log "$OUT/pc2b_predict_stdout.log" 2>/dev/null; then
    ok=0; reason="$reason; PC2b: provenance error message absent (raw deref crash?)"
  fi

  # (c): control, untouched model
  local vdir4="$OUT/pc2c"; mkdir -p "$vdir4"
  (
    cd "$REPO" || exit 1
    bash predict_class.sh -i "$OUT/p1_subset3.csv" -s subjectid -b "$m_c" -o "$vdir4"
  ) > "$OUT/pc2c_predict_stdout.log" 2>&1
  local rc_c=$?
  if [ $rc_c -ne 0 ] || [ ! -f "$vdir4/PREDICTION/data_subset.csv" ]; then
    ok=0; reason="$reason; PC2c control rc=$rc_c (happy path changed)"
  fi

  if [ $ok -eq 1 ]; then
    pass PC2
  else
    fail PC2 "$reason; see $OUT/pc2*_predict_stdout.log"
  fi
}

# ---------------------------------------------------------------------------
# PC3: connectivity_predict.sh without -a -> clean mandatory-flag error (S-H2)
# ---------------------------------------------------------------------------
pc3() {
  echo "=== PC3: conn predict without -a ==="
  local ok=1 reason=""
  local pdir="$OUT/pc3"; mkdir -p "$pdir"
  local bmodel="$OUT/p1_repo/OUTPUT/canary_group_final_svm_model.Rdata"
  if [ ! -f "$bmodel" ]; then
    # any existing .Rdata passes sys_init's -b checks; PC3 never loads a model
    Rscript -e 'save(dummy = 1, file = "'"$OUT"'/pc3_dummy.Rdata")' >/dev/null 2>&1 \
      || { fail PC3 "dummy model creation failed"; return; }
    bmodel="$OUT/pc3_dummy.Rdata"
  fi
  (
    cd "$REPO" || exit 1
    bash connectivity_predict.sh -i "$CAN/canary_data/canary_conn_transform.mat" \
      -s sampleid -b "$bmodel" -o "$pdir"
  ) > "$OUT/pc3_predict_stdout.log" 2>&1
  local rc=$?
  if [ $rc -eq 0 ]; then ok=0; reason="exit was 0 (-a omission accepted)"
  elif ! grep -qi "mandatory" "$OUT/pc3_predict_stdout.log"; then
    ok=0; reason="no mandatory-flag message (opaque downstream failure instead)"
  fi
  if [ $ok -eq 1 ]; then
    pass PC3
  else
    fail PC3 "$reason; see $OUT/pc3_predict_stdout.log"
  fi
}

# ---------------------------------------------------------------------------
# PC4: pred CLI hygiene (S-L4 -p validation, S-M1 wrong -s banner)
# ---------------------------------------------------------------------------
pc4() {
  echo "=== PC4: pred CLI hygiene ==="
  local model="$OUT/p1_repo/OUTPUT/canary_group_final_svm_model.Rdata"
  if [ ! -f "$model" ]; then
    fail PC4 "no P1 model RData found (requires P1 to have run first)"
    return
  fi
  ensure_subset
  local ok=1 reason=""
  # separate -o per sub-run: a shared dir let an earlier sub-run's _2D.csv
  # satisfy a later sub-run's check_file (false success, masked the assertion)
  local pdir_a="$OUT/pc4a" pdir_b="$OUT/pc4b" pdir_c="$OUT/pc4c"
  mkdir -p "$pdir_a" "$pdir_b" "$pdir_c"

  # (a) -p abc, (b) -p 0 -> shell-layer validation error
  (
    cd "$REPO" || exit 1
    bash predict_class.sh -i "$OUT/p1_subset3.csv" -s subjectid -b "$model" -p abc -o "$pdir_a"
  ) > "$OUT/pc4a_predict_stdout.log" 2>&1
  local rc_a=$?
  if [ $rc_a -eq 0 ]; then ok=0; reason="PC4a: -p abc exit was 0"
  elif ! grep -q -- "-p requires a positive integer" "$OUT/pc4a_predict_stdout.log"; then
    ok=0; reason="PC4a: -p abc validation message absent"
  fi
  (
    cd "$REPO" || exit 1
    bash predict_class.sh -i "$OUT/p1_subset3.csv" -s subjectid -b "$model" -p 0 -o "$pdir_b"
  ) > "$OUT/pc4b_predict_stdout.log" 2>&1
  local rc_b=$?
  if [ $rc_b -eq 0 ]; then ok=0; reason="$reason; PC4b: -p 0 exit was 0"
  elif ! grep -q -- "-p requires a positive integer" "$OUT/pc4b_predict_stdout.log"; then
    ok=0; reason="$reason; PC4b: -p 0 validation message absent"
  fi

  # (c) wrong -s column -> specific banner (pre-fix: generic check_file failure)
  (
    cd "$REPO" || exit 1
    bash predict_class.sh -i "$OUT/p1_subset3.csv" -s wrong_column -b "$model" -o "$pdir_c"
  ) > "$OUT/pc4c_predict_stdout.log" 2>&1
  local rc_c=$?
  if [ $rc_c -eq 0 ]; then ok=0; reason="$reason; PC4c: wrong -s exit was 0"
  elif ! grep -q -- "-s or variable not found" "$OUT/pc4c_predict_stdout.log"; then
    ok=0; reason="$reason; PC4c: specific -s banner absent (generic failure instead)"
  fi

  if [ $ok -eq 1 ]; then
    pass PC4
  else
    fail PC4 "$reason; see $OUT/pc4*_predict_stdout.log"
  fi
}

# ---------------------------------------------------------------------------
# PC5: merge_rdata failure must abort, never print "Done!" (S-M8)
# ---------------------------------------------------------------------------
pc5() {
  echo "=== PC5: merge_rdata exit status ==="
  local src="$OUT/p1_repo/OUTPUT/canary_group_final_svm_model.Rdata"
  if [ ! -f "$src" ]; then
    fail PC5 "no P1 model RData found (requires P1 to have run first)"
    return
  fi
  local tmp="$OUT/pc5"
  mkdir -p "$tmp/LOG"
  echo "this is not an RData file" > "$tmp/fake_source.Rdata"
  cp "$src" "$tmp/target_model.Rdata"
  (
    cd "$REPO" || exit 1
    source ./src/utils
    OUT_DIR="$tmp"
    CURRENT_DAY="pc5test"
    COLOUR_RED=""; COLOUR_GREEN_L=""; NO_COLOUR=""
    merge_rdata "$tmp/fake_source.Rdata" "$tmp/target_model.Rdata"
  ) > "$OUT/pc5_stdout.log" 2>&1
  local rc=$?
  local ok=1 reason=""
  if [ $rc -eq 0 ]; then ok=0; reason="failed merge exited 0"
  elif ! grep -q "merge failed" "$OUT/pc5_stdout.log"; then
    ok=0; reason="'merge failed' error message absent"
  fi
  if grep -q "Done!" "$OUT/pc5_stdout.log"; then
    ok=0; reason="$reason; false-success 'Done!' printed despite failed merge"
  fi
  if [ $ok -eq 1 ]; then
    pass PC5
  else
    fail PC5 "$reason; see $OUT/pc5_stdout.log"
  fi
}

# ---------------------------------------------------------------------------
# PC6: contrast sentinel must quit in input_dat_process_2d.R (R-L1/B-N4)
#   Pre-fix: R cats contrast_none_existent WITHOUT quit(), keeps printing,
#   the shell exact-match check misses the sentinel, and the pipeline dies
#   (or worse, proceeds) far from the cause.
# ---------------------------------------------------------------------------
pc6() {
  echo "=== PC6: contrast sentinel quit ==="
  local ok=1 reason=""
  local dir="$OUT/pc6"
  mkdir -p "$dir"
  (
    cd "$REPO" || exit 1
    bash train_class.sh -i "$CAN/canary_data/canary_group.csv" -s subjectid -g groupid \
      -c "XX-YY" -l -m "$CAN/canary_data/config_linear" -o "$dir"
  ) > "$OUT/pc6_train_stdout.log" 2>&1
  local rc=$?
  if [ $rc -eq 0 ]; then ok=0; reason="bad contrast exited 0 (false success)"
  elif ! grep -q "contrast groups not matching input data groups" "$OUT/pc6_train_stdout.log"; then
    ok=0; reason="contrast banner absent (sentinel missed / downstream death instead)"
  fi
  if [ $ok -eq 1 ]; then
    pass PC6
  else
    fail PC6 "$reason; see $OUT/pc6_train_stdout.log"
  fi
}

# ---------------------------------------------------------------------------
# driver
# ---------------------------------------------------------------------------
cd "$REPO"
if [ "$SCENARIOS" = "all" ]; then
  ORDER="P1 P2 P3 P4 P5 P0 PC1 PC2 PC3 PC4 PC5 PC6"   # dependency order: P0/PC1/PC2/PC4/PC5 need P1, P5 needs P2, PC1b needs P4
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
    PC1) pc1 ;;
    PC2) pc2 ;;
    PC3) pc3 ;;
    PC4) pc4 ;;
    PC5) pc5 ;;
    PC6) pc6 ;;
    *) echo "Unknown scenario: $s (expected P0-P5, PC1-PC6 or 'all')"; exit 2 ;;
  esac
done

echo
echo "=== summary ==="
echo "passed: $PASS_COUNT  failed: $FAIL_COUNT${FAIL_LIST:+  (failed:$FAIL_LIST)}"
if [ $FAIL_COUNT -gt 0 ]; then
  exit 1
fi
exit 0