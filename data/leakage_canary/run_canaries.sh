#!/usr/bin/env bash
# run_canaries.sh — leakage & group-awareness canary suite for train_class.sh
# (G/T/U entries) and train_reg.sh (RG entries).
#
# Usage: bash data/leakage_canary/run_canaries.sh [OUT_ROOT]
#   OUT_ROOT defaults to a temp dir; must be pre-created dirs are made here.
#
# What it checks (see make_canaries.R for the data design):
#   G1. canary_group.csv (16-bit subject fingerprint + weak signal), CV-only,
#       FS on  -> nested CV AUC must be at the honest signal level (~0.6-0.75).
#       A row-level (non-group-aware) CV scores ~1.0 here (measured 1.000 on
#       the pre-fix code path).
#   G2. canary_group.csv, regular mode, -l (nofs) -> final CV AUC at honest
#       level; also verifies the nofs repeated-sampleid crash fix. With an
#       RBF kernel the subject fingerprint is partially interpolable, so use
#       the linear-kernel config (config_linear) for the sharpest reading.
#   T1. canary_transform.csv, regular mode, -l -> dat_transform_param must
#       equal the TRAINING-ONLY fit (verify_transform_fit.R).
#   T2. canary_transform.csv, CV-only mode, -l -> dat_transform_param must
#       equal the WHOLE-DATASET fit (final model trains on all data; the
#       nested/final CV estimates use per-fold fits internally).
#   U1. canary_uk.csv (smooth subject-index fingerprint + 8 signals + 50
#       noise), CV-only, -k -> univariate screening runs in-fold on the full
#       _2D.csv: the run must complete (the in-fold limma screen needs ~60
#       features; see make_canaries.R) and the nested CV AUC must be at the
#       honest signal level (~0.8-0.9), never ~1.0, and F_subj must not be
#       among the selected features. NOTE: uses config_uk (smaller RF trees)
#       to keep runtime reasonable; leakage semantics are unchanged.
#   RG1-RG3. canary_reg_group.csv (continuous subject-level outcome + 16-bit
#       subject fingerprint): honest final-CV RMSE ~1.03; a row-level (leaking)
#       path collapses RMSE to the within-subject noise sd (~0.25).
#       RG1: CV-only, -l (nofs). RG2: CV-only, -u (in-fold univariate + nested
#       CV). RG3: regular mode.
#   GC1-GC7. Phase 2 silent-correctness red-baseline canaries (design §5 of
#       docs/sessions/session-20261217-phase2_silent_correctness_fix_plan.md).
#       Each FAILS on the pre-fix tree and passes only after its fix commit.
#       They tolerate nonzero exits and collect PASS/FAIL verdicts instead of
#       aborting under `set -e` (see the GC section below).
set -e
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
CAN="$REPO/data/leakage_canary"
OUT="${1:-/tmp/leakage_canary_runs}"
mkdir -p "$OUT"

cd "$REPO"

run() { # $1=label $2=dir rest=flags
  local label="$1" dir="$2"; shift 2
  mkdir -p "$OUT/$dir"
  echo "=== $label ==="
  bash train_class.sh "$@" -o "$OUT/$dir" > "$OUT/${dir}_stdout.log" 2>&1
  echo "$label: exit=$?"
}

run_reg() { # $1=label $2=dir rest=flags (drives train_reg.sh)
  local label="$1" dir="$2"; shift 2
  mkdir -p "$OUT/$dir"
  echo "=== $label ==="
  bash train_reg.sh "$@" -o "$OUT/$dir" > "$OUT/${dir}_stdout.log" 2>&1
  echo "$label: exit=$?"
}

run G1_cvonly_fs g1_cvonly_fs \
  -i "$CAN/canary_data/canary_group.csv" -s subjectid -g groupid -c "TC-HC" -x
run G2_regular_nofs_linear g2_regular_nofs \
  -i "$CAN/canary_data/canary_group.csv" -s subjectid -g groupid -c "TC-HC" -l \
  -m "$CAN/canary_data/config_linear"
run T1_transform_regular t1_transform_reg \
  -i "$CAN/canary_data/canary_transform.csv" -s subjectid -g groupid -c "TC-HC" -l
run T2_transform_cvonly t2_transform_cv \
  -i "$CAN/canary_data/canary_transform.csv" -s subjectid -g groupid -c "TC-HC" -l -x
run U1_cvonly_k u1_cvonly_k \
  -i "$CAN/canary_data/canary_uk.csv" -s subjectid -g groupid -c "TC-HC" -k -x \
  -m "$CAN/canary_data/config_uk"
run_reg RG1_cvonly_nofs rg1_cvonly_nofs \
  -i "$CAN/canary_data/canary_reg_group.csv" -s subjectid -y score -l -x
run_reg RG2_cvonly_u rg2_cvonly_u \
  -i "$CAN/canary_data/canary_reg_group.csv" -s subjectid -y score -u -x
run_reg RG3_regular rg3_regular \
  -i "$CAN/canary_data/canary_reg_group.csv" -s subjectid -y score

echo
echo "=== transform fit verification ==="
Rscript "$CAN/verify_transform_fit.R" "$OUT/t1_transform_reg/OUTPUT" canary_transform regular
Rscript "$CAN/verify_transform_fit.R" "$OUT/t2_transform_cv/OUTPUT" canary_transform cvonly

echo
echo "=== AUC summaries (honest signal level ~0.6-0.75; row-level leak ~1.0) ==="
for d in g1_cvonly_fs g2_regular_nofs t1_transform_reg t2_transform_cv u1_cvonly_k; do
  f=$(ls "$OUT/$d/OUTPUT/"*_svm_results.txt 2>/dev/null | head -1)
  echo "--- $d"
  grep -E "AUC[(]mean[)]" "$f" 2>/dev/null || echo "(no AUC lines)"
done

echo
echo "=== regression final-CV RMSE (honest level ~1.03; row-level leak ~0.25) ==="
for d in rg1_cvonly_nofs rg2_cvonly_u rg3_regular; do
  f=$(ls "$OUT/$d/OUTPUT/"*_svm_results.txt 2>/dev/null | head -1)
  echo "--- $d"
  grep -E "Group-aware CV folds|per-fold CV RMSE|final CV RMSE|nested.cv.rmse" "$f" 2>/dev/null || echo "(no RMSE lines)"
done

# ---------------------------------------------------------------------------
# Phase 2 silent-correctness canaries GC1-GC7.
#
# RED-BASELINE design: every GC entry fails on the pre-fix tree and must turn
# green with its Phase 2 fix commit (GC1: 2a/M-F1; GC2: 2b/M-F2; GC3: 2e/M-F3
# + B-N6; GC4a: 2d/B-N3, GC4b: 2f/R-H5; GC5: 2g/B-N11; GC6: 2c/S-M9;
# GC7: 2c/S-M9 + N-P2-1). Recorded red baselines: session addendum §10 of the
# plan doc.
# NOTE: GC1 was wired evidence-only (BLOCKED) at Step 0 because the single-core
# e1071mc path ignores sampleIds; batch 2a re-enabled its verdict via the D8
# n_cores force (final-model fits pass sampleIds and force n_cores >= 2 when
# repeated sampleids exist).
#
# set -e handling: unlike the entries above, the GC runners tolerate a nonzero
# train_class.sh exit and each assertion records a PASS/FAIL verdict; the
# script exits 1 at the end if any verdict failed. This lets the SAME harness
# run pre-fix (red: FAIL lines, exit 1) and post-fix (green: exit 0).
# GC6/GC7 intentionally require a nonzero exit even when green: the sentinel
# must abort the pipeline with the actionable red banner.
# ---------------------------------------------------------------------------
GC_FAIL_LIST=""
GC_LAST_RC=0
gc_verdict() { # $1=id  $2=0 pass / nonzero fail  $3=reason (printed on fail)
  if [ "$2" -eq 0 ]; then
    echo "GC PASS $1"
  else
    echo "GC FAIL $1: $3"
    GC_FAIL_LIST="$GC_FAIL_LIST $1"
  fi
}
run_gc() { # $1=dir  rest=train_class.sh flags; records exit code, never aborts
  local dir="$1"; shift
  mkdir -p "$OUT/$dir"
  echo "--- $dir"
  GC_LAST_RC=0
  bash train_class.sh "$@" -o "$OUT/$dir" > "$OUT/${dir}_stdout.log" 2>&1 || GC_LAST_RC=$?
  echo "$dir: exit=$GC_LAST_RC"
}
results_txt() { ls "$1/OUTPUT/"*_svm_results.txt 2>/dev/null | head -1; }

echo
echo "=== GC1 gc_group_tuning (M-F1 + D8: final-model internal CV must be group-aware) ==="
run_gc gc1_group_tuning \
  -i "$CAN/canary_data/canary_group.csv" -s subjectid -g groupid -c "TC-HC" \
  -m "$CAN/canary_data/config_gc1"
# honesty assertion: internal-CV accuracy at the group level (< 0.85), not the
# fingerprint-memorization level (~1.0). Pre-fix evidence-only run measured
# 0.84375 (FS on keeps only 3 collision-prone fingerprint bits, diluting
# row-level memorization), so the threshold is the honest-level bound, not the
# Step 0 prediction. Accuracy line goes to STDOUT (deviation D-5), not the
# results txt.
acc="$(grep -m1 'Total internal cross-validation accuracy:' "$OUT/gc1_group_tuning_stdout.log" | awk '{print $NF}')"
m1="$OUT/gc1_group_tuning/OUTPUT/canary_group_final_svm_model.Rdata"
if [ $GC_LAST_RC -ne 0 ] || [ ! -f "$m1" ]; then
  gc_verdict GC1 1 "run exit=$GC_LAST_RC, model RData present: $([ -f "$m1" ] && echo yes || echo no)"
elif [ -z "$acc" ] || ! awk -v a="$acc" 'BEGIN{exit !(a < 0.85)}'; then
  gc_verdict GC1 1 "internal-CV accuracy=${acc:-<none>} not at the honest group level (< 0.85): row-level tuning memorizes the subject fingerprint"
else
  # fix-engagement sanity checks (M-F1 + D8): sampleIds reached the package and
  # the n_cores force engaged (e1071mc ignores sampleIds when n_cores <= 1)
  gc1_msg="$(Rscript -e '
    e <- new.env(); load(commandArgs(TRUE)[1], envir = e)
    sids <- e$svm_m$sampleIds
    if (is.null(sids)) stop("svm_m$sampleIds is NULL: sampleIds did not reach rbioClass_svm")
    ncores <- e$svm_m$n_cores
    if (is.null(ncores) || ncores < 2L)
      stop("svm_m$n_cores = ", format(ncores), ": D8 n_cores force did not engage on the repeated-id canary")
  ' "$m1" 2>&1)" && gc1_ok=0 || gc1_ok=1
  gc_verdict GC1 "$gc1_ok" "${gc1_msg:-fix-engagement check failed with no message}"
fi

echo
echo "=== GC2 gc_raw_nested_cv (M-F2: regular-mode nested CV must receive raw data) ==="
run_gc gc2_raw_nested_cv \
  -i "$CAN/canary_data/canary_gc2.csv" -s subjectid -g groupid -c "TC-HC" -u \
  -m "$CAN/canary_data/config_gc2"
f="$(results_txt "$OUT/gc2_raw_nested_cv")"
m="$OUT/gc2_raw_nested_cv/OUTPUT/canary_gc2_final_svm_model.Rdata"
if [ $GC_LAST_RC -ne 0 ] || [ ! -f "$m" ]; then
  gc_verdict GC2 1 "run exit=$GC_LAST_RC, model RData present: $([ -f "$m" ] && echo yes || echo no) (pre-fix: z-scored input trips the package log2(x+2) gate -> fs_failure swallowed in the sink -> generic file-not-found abort)"
elif [ -z "$f" ] || ! grep -q 'CV-SVM-rRF-FS.*AUC(mean)' "$f"; then
  gc_verdict GC2 1 "run completed but no nested-CV AUC(mean) lines in the results txt"
elif ! awk '/CV-SVM-rRF-FS.*AUC[(]mean[)]/ {v=$NF; if (v >= 0.95) bad=1} END{exit bad}' "$f"; then
  gc_verdict GC2 1 "nested-CV AUC(mean) at/above 0.95 — not at the honest signal level"
else
  gc_verdict GC2 0 ""
fi

echo
echo "=== GC3 gc_auc_labels (M-F3/B-N6: per-class CV AUCs must keep their labels) ==="
run_gc gc3_auc_labels \
  -i "$CAN/canary_data/canary_gc3.csv" -s subjectid -g groupid -c "A-B" -x \
  -m "$CAN/canary_data/config_gc3"
f="$(results_txt "$OUT/gc3_auc_labels")"
if [ $GC_LAST_RC -ne 0 ] || [ -z "$f" ]; then
  gc_verdict GC3 1 "run exit=$GC_LAST_RC, results txt present: $([ -n "$f" ] && echo yes || echo no)"
else
  gc3_msg="$(Rscript -e '
    f <- commandArgs(TRUE)[1]
    lines <- grep("^Final CV .* AUC[(]mean[)]:", readLines(f, warn = FALSE), value = TRUE)
    if (!length(lines)) stop("no Final CV AUC(mean) lines in results txt")
    get_v <- function(cls) {
      l <- grep(paste0("^Final CV ", cls, " AUC[(]mean[)]:"), lines, value = TRUE)
      if (!length(l)) return(NA_real_)
      suppressWarnings(as.numeric(sub(".*AUC[(]mean[)]: ", "", l[1])))
    }
    a <- get_v("A"); b <- get_v("B"); cc <- get_v("C")
    if (is.na(a) || is.na(b) || is.na(cc))
      stop(sprintf("class AUCs missing/non-numeric (A=%s B=%s C=%s): positional extraction hit an out-of-bounds or NA slot", a, b, cc))
    if (!(a >= 0.95))
      stop(sprintf("class A (perfectly separable) AUC(mean)=%.4f < 0.95: the ~1.0 AUC landed under the wrong class label", a))
    if (!(b < 0.95 && cc < 0.95))
      stop(sprintf("noise classes B/C not at random level (B=%.4f C=%.4f)", b, cc))
  ' "$f" 2>&1)" && gc3_ok=0 || gc3_ok=1
  gc_verdict GC3 "$gc3_ok" "${gc3_msg:-Rscript verdict failed with no message}"
fi

echo
echo "=== GC4 gc_nofs_single_feature (GC4a: B-N3 crash; GC4b: R-H5 feature list) ==="
run_gc gc4a_nofs_single_feature \
  -i "$CAN/canary_data/canary_single_feature.csv" -s subjectid -g groupid -c "TC-HC" -l \
  -m "$CAN/canary_data/config_gc4"
rc4a=$GC_LAST_RC
m4a="$OUT/gc4a_nofs_single_feature/OUTPUT/nofs_canary_single_feature_final_svm_model.Rdata"
if [ $rc4a -ne 0 ] || [ ! -f "$m4a" ]; then
  gc_verdict GC4a 1 "-l single-feature run exit=$rc4a, model RData present: $([ -f "$m4a" ] && echo yes || echo no) (pre-fix: bare SVM_PERM_METHOD lookup crashes ml_svm_nofs.R before save())"
else
  gc_verdict GC4a 0 ""
fi
run_gc gc4b_fs_single_feature \
  -i "$CAN/canary_data/canary_single_feature.csv" -s subjectid -g groupid -c "TC-HC" \
  -m "$CAN/canary_data/config_gc4"
rc4b=$GC_LAST_RC
m4b="$OUT/gc4b_fs_single_feature/OUTPUT/canary_single_feature_final_svm_model.Rdata"
if [ $rc4b -ne 0 ] || [ ! -f "$m4b" ]; then
  gc_verdict GC4b 1 "FS single-feature run exit=$rc4b, model RData present: $([ -f "$m4b" ] && echo yes || echo no)"
else
  gc4b_msg="$(Rscript -e '
    e <- new.env(); load(commandArgs(TRUE)[1], envir = e)
    feats <- e$svm_rf_selected_features
    if (is.null(feats)) stop("svm_rf_selected_features not found in the model RData")
    if ("sampleid" %in% feats) stop("svm_rf_selected_features includes sampleid: ", paste(feats, collapse = ","))
  ' "$m4b" 2>&1)" && gc4b_ok=0 || gc4b_ok=1
  gc_verdict GC4b "$gc4b_ok" "${gc4b_msg:-Rscript verdict failed with no message}"
fi

echo
echo "=== GC5 gc_seed_zero (B-N11: random_state=0 must seed; two runs identical) ==="
run_gc gc5_seed_a \
  -i "$CAN/canary_data/canary_group.csv" -s subjectid -g groupid -c "TC-HC" -l \
  -m "$CAN/canary_data/config_gc5"
rca=$GC_LAST_RC; fa="$(results_txt "$OUT/gc5_seed_a")"
run_gc gc5_seed_b \
  -i "$CAN/canary_data/canary_group.csv" -s subjectid -g groupid -c "TC-HC" -l \
  -m "$CAN/canary_data/config_gc5"
rcb=$GC_LAST_RC; fb="$(results_txt "$OUT/gc5_seed_b")"
if [ $rca -ne 0 ] || [ $rcb -ne 0 ] || [ -z "$fa" ] || [ -z "$fb" ]; then
  gc_verdict GC5 1 "run exits a=$rca b=$rcb; results txt present: $([ -n "$fa" ] && echo yes || echo no)/$([ -n "$fb" ] && echo yes || echo no)"
elif ! cmp -s "$OUT/gc5_seed_a/OUTPUT/nofs_canary_group_final_svm_model.Rdata" "$OUT/gc5_seed_b/OUTPUT/nofs_canary_group_final_svm_model.Rdata"; then
  gc_verdict GC5 1 "model RData not byte-identical between the two random_state=0 runs (if (0) is falsy -> unseeded; seed=1 runs verified byte-identical, so a mismatch here is the B-N11 bug)"
elif ! diff <(grep 'AUC(mean)' "$fa") <(grep 'AUC(mean)' "$fb") > "$OUT/gc5_auc_diff.log" 2>&1; then
  gc_verdict GC5 1 "results-txt AUC(mean) lines differ between the two random_state=0 runs (if (0) is falsy -> unseeded); diff in $OUT/gc5_auc_diff.log"
else
  gc5_msg="$(Rscript -e '
    ea <- new.env(); eb <- new.env()
    load(commandArgs(TRUE)[1], envir = ea); load(commandArgs(TRUE)[2], envir = eb)
    for (nm in c("svm_m", "final_cv_auc", "dat_transform_param")) {
      d <- tryCatch(all.equal(get(nm, ea), get(nm, eb)),
                    error = function(e) paste("comparison error:", conditionMessage(e)))
      if (!isTRUE(d))
        stop(sprintf("loaded object %s differs between the two random_state=0 runs: %s",
                     nm, paste(utils::capture.output(d), collapse = " | ")))
    }
  ' "$OUT/gc5_seed_a/OUTPUT/nofs_canary_group_final_svm_model.Rdata" \
    "$OUT/gc5_seed_b/OUTPUT/nofs_canary_group_final_svm_model.Rdata" 2>&1)" && gc5_ok=0 || gc5_ok=1
  gc_verdict GC5 "$gc5_ok" "${gc5_msg:-Rscript verdict failed with no message}"
fi

echo
echo "=== GC6 gc_sentinel_fs_failure (S-M9: fs_failure must reach the shell with the actionable banner) ==="
run_gc gc6_sentinel_fs_failure \
  -i "$CAN/canary_data/canary_uk.csv" -s subjectid -g groupid -c "TC-HC" -u \
  -m "$CAN/canary_data/config_gc6"
if [ $GC_LAST_RC -eq 0 ]; then
  gc_verdict GC6 1 "train_class.sh exited 0 — the impossibly small uni_alpha did not trip the in-fold screen"
elif ! grep -q "CV-rRF-FS-SVM failed" "$OUT/gc6_sentinel_fs_failure_stdout.log"; then
  gc_verdict GC6 1 "exit=$GC_LAST_RC but no 'CV-rRF-FS-SVM failed' banner in the stdout log (pre-fix: the sentinel is cat'ed inside the sink and never reaches the shell; generic file-not-found abort instead)"
else
  gc_verdict GC6 0 ""
fi

echo
echo "=== GC7 gc_sentinel_conflict_nofs (S-M9/N-P2-1: conflicting_sampleid must be checked in nofs mode too) ==="
run_gc gc7_sentinel_conflict_nofs \
  -i "$CAN/canary_data/canary_gc7.csv" -s subjectid -g groupid -c "TC-HC" -l \
  -m "$CAN/canary_data/config_gc4"
if [ $GC_LAST_RC -eq 0 ]; then
  gc_verdict GC7 1 "train_class.sh exited 0 despite a conflicting repeated sampleid"
elif ! grep -q "different class labels" "$OUT/gc7_sentinel_conflict_nofs_stdout.log"; then
  gc_verdict GC7 1 "exit=$GC_LAST_RC but no conflicting-sampleid banner in the stdout log (pre-fix: the LFLAG guard skips the check in -l mode; generic file-not-found abort instead)"
else
  gc_verdict GC7 0 ""
fi

echo
echo "=== GC summary ==="
if [ -n "$GC_FAIL_LIST" ]; then
  echo "GC canaries FAILED (expected on the pre-fix tree; each must turn green with its Phase 2 fix commit):$GC_FAIL_LIST"
  exit 1
fi
echo "All GC canaries passed."
