# Session 2026-12-16 — Phase 1 execution: prediction path restored

## Metadata

- **Date:** 2026-12-16 (execution started 2026-12-15)
- **Task:** verify and execute Phase 1 of the classification bug-fix roadmap (restore the prediction path), test thoroughly, export this summary.
- **Spec inputs (read before any edit):**
  - `docs/sessions/session-20261215-phase1_prediction_path_fix_plan.md` (the detailed plan, incl. §6 implementation prompt; execution addendum appended at §9)
  - `docs/sessions/session-20261215-classification_bug_fix_roadmap.md` (Phase 1 definition, acceptance gate)
  - `docs/sessions/session-20261215-classification_bug_assessment.md` (findings S-C2, S-C1, R-C1, S-H1, R-H1, R-H2, M-F7/R-H6, R-H3, S-L10)

## Plan verification (before implementing)

Every §1 claim of the fix plan was re-verified against the live tree and confirmed: the `pred_config_init.sh:18` syntax error reproduces (`bash -n` exit 2); `sys_check.sh` creates only `LOG/`+`OUTPUT/`; the literal `"MODEL_FILE"` at `connectivity_predict.sh:35`; both nofs save lists omit `svm_rf_selected_features`; `pred_classif.R` dereferences it unconditionally and `predict_class.sh` prints the "Pie charts" banner with exit 0 on empty stdout; the `setwd(RES_OUT_DIR)` + relative-path pattern in the nine R files; the `cv_ml_svm.R` single-feature branch missing four save-list objects; `rbioUtil_fscount_plot(NULL)` before `save()`; the conditional `dat_transform_param` assignment; the `-o` fallback to `.`. Verdict: **sound and executable**, with three plan corrections already recorded in the plan's §3 (R-H3 folded into 1d; §3.2 Option A adopted; R-H5 left to Phase 2). Two further plan errors were found during execution (D2: the PIPESTATUS mechanism does not work in bash; D3: the 1c file list missed the two PLS-DA validation files) — full list in the plan's addendum §9.6.

## What was implemented (commits)

| Commit | Batch | Content |
|---|---|---|
| `7efb90c` | 1a | S-C2 syntax fix; PREDICTION dirs in `sys_check.sh` (APP_NAME-guarded); `APP_NAME` added to `connectivity_predict.sh`; `-o` mkdir slice in all four sys_init files |
| `ae09b68` | 1b | S-H1 `$MODEL_FILE`; `svm_rf_selected_features` defined+saved in both nofs writers; warned legacy fallback in `pred_classif.R`; pipefail-based false-success guards in both pred shells |
| `d84377b` | 1c | R-H1: `normalizePath` before `setwd` in 11 R files (the nine planned + `plsda_val_svm.R` + `cv_plsda_val_svm.R`) |
| `c5fb512` | 1d | R-H2 inits + fscount_plot guards (both twins) + R-H3 `dat_transform_param <- NULL` pre-init in `cv_ml_svm.R`; plus three approved single-feature blocker fixes: `input_dat_process_2d.R` single-column drops, `ml_svm.R` bare `SVM_PERM_METHOD`, `ml_svm.R` unguarded training hcluster |

Plus untracked (D1: `data/` is gitignored, matching the existing canary suite): `data/leakage_canary/run_predict_smoke.sh` (P0-P5 smoke harness) and `data/leakage_canary/canary_data/canary_single_feature.csv`.

## Verification summary

- **Red baseline (pre-fix):** P1/P2/P4/P0 red with the exact failure modes the plan predicted (R-H1 `./OUTPUT/./OUTPUT` path doubling; S-C1 missing `PREDICTION_LOG`; the new `input_dat_process_2d.R` single-column crash).
- **Post-1a:** predict runs get past source time; fresh `-o`, `PREDICTION/`, `PREDICTION_LOG/` created; `_2D.csv` written; zero syntax/redirect errors.
- **Post-1b:** P2 PASS (nofs train → predict; 18-feature list persisted and used); legacy model succeeds through the warned fallback; P5a/P5b (broken model paths) exit 1 with real errors and never print the false-success banner; conn predict end-to-end (160 pie charts, rc=0).
- **Post-1c:** smoke P1/P2/P3/P5/P0 all PASS (P1 exercises the default-`-o` flow in a scratch repo copy — the R-H1 trigger); class canary suite `run_canaries.sh` exit 0 with all 8 entries green and numbers **bit-identical to the pre-edit baseline** (no behavior change in training, only path resolution); conn suite G1+T1 green on 1c code; T2/U1/U2 re-run from a frozen copy after the original 10h run was wall-killed mid-T2: all green (T2/U1/U2 exit 0; transform-fit verifications 480 PASS / 0 FAIL; final-CV AUC T2 0.742, U1 0.711, U2 0.730)
- **Post-1d:** P4 PASS (single-feature FS, regular + `-x`: SVM and PLS-DA models written, hcluster failures logged-and-skipped, no fscount crash); targeted R-H3 check (`-x`, both transform flags FALSE) saves the model with `dat_transform_param = NULL`; P1 re-run on 1d code PASS (multi-feature regular-FS regression guard).

## Phase 1 acceptance gate status

(a) regular FS train → predict: **PASS** (P1, default `-o` and custom `-o`); (b) `-l` nofs train → predict: **PASS** (P2); (c) conn train → conn predict: **PASS** (P3, fresh `-o`); (d) single-feature FS regular + CV-only: **PASS** (P4, after the approved N5-N7 fixes); (e) broken model path → nonzero exit with a real error, never the false-success banner: **PASS** (P5a/P5b). Fresh custom `-o` auto-creation: **PASS** (P0, §3.2 Option A).

## New findings recorded (not fixed; backlog for the roadmap)

N1 (pred input with a character group column crashes the transform), N2 (duplicate sampleids crash `pred_classif.R` rownames), N3 (single-feature univariate heatmaps fail; tolerated by the stage flow), N4 (1-row dataset drop-to-vector, theoretical). Details and suggested phase homes: plan addendum §9.7. N5-N7 were fixed inside 1d.

## Follow-ups

- Phase 2 canary for R-H5 must still see the pre-fix failing baseline (§3.3 respected: the single-feature `svm_rf_selected_features` still keeps `sampleid`).
- `cv_ml_svm_nofs.R` half of R-H3 → Phase 2 batch 2d.
- The conn canary suite needs >10h wall-clock for a full pass on this machine (T2 `-l -x` alone >7.6h); consider a faster conn config or splitting the suite for future gates.
- Stage-level R exit-status checks in `train_class.sh`/`connectivity_ml.sh` (S-M9 family) remain Phase 2c/3 work; they are why N3 fails silently.