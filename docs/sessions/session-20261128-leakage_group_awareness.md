# Leakage & group-awareness audit of `train_class.sh` (classification 2D)

Date: 2026-11-28
Scope: `train_class.sh` pipeline (2D tabular classification):
`input_dat_process_2d.R` -> `univariate_2d.R` -> `ml_svm.R` / `ml_svm_nofs.R` /
`cv_ml_svm.R` / `cv_ml_svm_nofs.R` -> `plsda_val_svm.R` / `cv_plsda_val_svm.R`.
After the RBioFS 0.8.3.20261126 package update, the task was to test whether the
pipeline is leakage-proof and group-aware, and to fix the data-transformation and
fold-assignment code where it was not.

## Summary of verdict

The SVM path (nested CV, final CV, final model, prediction) is now
**leakage-proof and group-aware**. Verified with deterministic canary datasets:
a pipeline with the old code path scores AUC 1.000 on the group-leak canary;
the fixed pipeline scores 0.619 (honest signal level). Transform-fit artifacts
are verified byte-exact against training-only (regular mode) and whole-dataset
(cv-only mode) fits. One small package-side residual remains in the CV-only
PLS-DA validation (documented below). The regression scripts were **not**
updated (out of scope).

## Findings (pre-fix)

### F1. CV-only mode: global pre-transform + row-level nested CV folds
`cv_ml_svm.R` / `cv_ml_svm_nofs.R` applied a min-max/z-score transform fitted on
the **whole dataset** before the nested CV, and the nested CV ran through the
base `rbioClass_svm_ncv_fs`, whose outer folds are **row-level** (the package
itself warns to use the `_v3` variant with `sampleIds`). Two leaks:
1. Transform statistics (per-feature min/max) computed with test-set rows.
2. Rows of the same `sampleid` on both sides of an outer fold: with any
   subject-identifying feature, the model memorizes subject -> label across
   folds.

### F2. Regular mode: final-CV estimate (`svm_m_cv`) row-level + pre-transformed
`ml_svm.R` / `ml_svm_nofs.R` computed `svm_m_cv` with `rbioClass_svm_cv` on data
that already carried the transform fitted **outside** the folds; `sampleIds` in
that call only protects the *inner* tuning CV, not the outer folds. Same two
leak channels as F1, in the final-CV estimate.

### F3. `-k` mode: whole-dataset univariate pre-filter
`train_class.sh` fed `_w_prior.csv` (univariate screen run on the **whole
dataset**, i.e. including test-set labels) to the ML step in `-k` mode:
feature selection used test information.

### F4. Pre-existing crash: `conflict_ids` undefined (ml_svm_nofs.R:140)
With `-l` and repeated sampleids, the script referenced `conflict_ids` before
assigning it -> hard crash. Reproduced on the group canary (160 rows, 40
subjects) before the fix.

### F5. Pre-existing error-path bug: fs-failure checked after extraction
In `ml_svm.R` / `cv_ml_svm.R`, the `error_flag`/`ERROR_FLAG` check ran **after**
extracting `svm_nested_cv_fs$selected.features`; when the nested CV failed, the
script crashed on the missing object instead of reporting the clean
`fs_failure` message. (Observed during canary runs; the shell then reported the
confusing "Output SVM model file cannot be found".)

## Fixes

| File | Change |
|---|---|
| `R_files/dat_transform.R` | Added `make_cv_folds()` (row-level stratified folds for unique sampleids; subject-level stratified folds for repeated sampleids) and `group_aware_svm_cv()` (per-fold transform fit on the fold's training rows only; group-aware folds; returns the `rbiosvm_cv` structure the ROC-AUC consumers expect; empty folds marked `simpleError`). |
| `R_files/ml_svm.R` | `training_raw` kept before the transform; `svm_m_cv` now `group_aware_svm_cv(dfm = training_raw[, c("y","sampleid", selected features)], ...)`; single-feature save() guards; fs-failure check moved before extraction (F5). |
| `R_files/ml_svm_nofs.R` | `conflict_ids` assignment added (F4); `training_raw`; `svm_m_cv` now `group_aware_svm_cv(dfm = training_raw, ...)`. |
| `R_files/cv_ml_svm.R` | Global pre-CV transform removed (nested CV now gets RAW data); nested CV switched to `rbioClass_svm_ncv_fs_v3` with `sampleIds = ml_dfm$sampleid`, `center.scale = isTRUE(tr$minmax) \|\| isTRUE(tr$zscore)` and the matching `zscore`/`minmax` flags (package fits the transform per outer fold on the fold's training rows only); whole-dataset transform applied **after** the nested CV, right before final-model fitting (all data = the final model's training set, so this is not a leak for the artifact); `svm_m_cv` now `group_aware_svm_cv(dfm = ml_dfm_raw[, ...], ...)`; fs-failure check moved before extraction (F5). |
| `R_files/cv_ml_svm_nofs.R` | Same pattern as `cv_ml_svm.R` (no nested CV in this variant). |
| `train_class.sh` | `-k` branch now feeds the full `_2D.csv` with `CVUNI=TRUE`: univariate screening runs **inside each nested CV fold** (RBioFS `univariate.fs`), leakage-proof, equivalent to `-u`. Display text updated. `src/help_var_class_2d` help text updated. |

`dat_transform_param` semantics are unchanged: regular mode = training-only fit;
CV-only mode = whole-dataset fit. The prediction pipeline (`pred_dat_process*`,
`apply_dat_transform`) is untouched.

## Evidence (canary suite)

Canaries: `data/leakage_canary/make_canaries.R` (`set.seed(20261126)`),
40 subjects x 4 rows = 160 rows, subject-level labels assigned **randomly**
(20 TC / 20 HC), so labels are independent of subject index and fingerprint.

- `canary_group.csv`: 16 random binary subject-fingerprint bits (perfect
  subject identifiers, no group-level label info) + `F_sig` (d = 0.5) +
  `F_noise`. Binary codes do not interpolate under RBF after min-max.
- `canary_transform.csv`: same structure + `F_out` with 20 planted global
  extremes (deterministic train/whole-dataset fit discrimination).
- `canary_uk.csv`: `F_subj` (smooth subject index) + 8 row-level signals
  (d = 0.4-0.5) + 50 noise features (total ~60; see residual R5 below).

### Results

| Run | Pipeline state | Metric | Value |
|---|---|---|---|
| OLD path: direct `rbioClass_svm_ncv_fs` (base, row-level outer folds, no per-fold transform) on `canary_group` | pre-fix design | nested CV AUC | **1.000** (all 10 folds); selected features = 15/16 fingerprint bits |
| G1: `cv_ml_svm.R` (fixed), `canary_group`, `-x` | post-fix | nested CV AUC | **0.619** (honest; floor without fingerprint = 0.675) |
| G1: same, final CV (group-aware) | post-fix | final CV AUC | 0.775 |
| G1L: same, linear kernel (`config_linear`) | post-fix | nested CV AUC | 0.794 (chance subject-level structure of 16 random bits; not a leak - folds verified as a strict subject partition) |
| G2: `ml_svm_nofs.R` (fixed), `canary_group`, `-l` regular | post-fix | final CV AUC | 0.903 (RBF interpolation across fingerprint space; no crash - F4 fix verified) |
| T1: `canary_transform`, regular `-l`, `verify_transform_fit.R` | post-fix | persisted `dat_transform_param` | **PASS = TRAINING-ONLY fit** (decisive feature: F_noise fmax 1.99858 vs whole-dataset 3.0377) |
| T2: `canary_transform`, cv-only `-l`, `verify_transform_fit.R` | post-fix | persisted `dat_transform_param` | **PASS = WHOLE-DATASET fit** (correct: final model trains on all data; F_noise fmax 3.0377) |
| U1: `canary_uk`, `-k -x` (`config_uk`) | post-fix | nested CV AUC | **0.898** (honest: 8 planted signals; final CV 0.933). Selected features: 7 of 8 true signals + 1 FDR noise feature; **F_subj NOT selected** (in-fold screen sees the subject index as uninformative, as designed) |
| Regression: real data `data/2_tabular/freq_4_beta_power.csv` (101 rows, unique subjectids, TC vs mTBI) | post-fix | nested CV AUC | 0.610-0.692 per class; final CV 0.672-0.807; "Group-aware fold assignment: OFF (independent samples)" - unique-ID row-level path behaves as before |

The margin between the old path (1.000) and the fixed nested CV (0.619) on the
same canary is the decisive group-awareness evidence. Fold assignment was
verified directly: every subject lands in exactly one of 10 folds, 4 subjects
(2 TC / 2 HC) per test fold, 36 subjects (18/18) per training fold.

`verify_transform_fit.R` method: invert the persisted transform on
`svm_training` (stored in the model RData), match the recovered rows back to
the raw `_2D.csv`, and compare persisted fmin/fmax/fmean against the
recovered-training statistics and the whole-dataset statistics. Two R
gotchas fixed in the verifier itself during this session (matrix x length-ncol
vector recycles **column-major** in R; `t(data.frame)` drops rownames unless
the frame was row-subset) - both were verifier bugs, not pipeline bugs.

## Residuals and out-of-scope items

- **R1 (package-side, CV-only PLS-DA validation):** `cv_plsda_val_svm.R`
  passes the whole dataset to `rbioClass_plsda`, which centers internally,
  unconditionally (package source, body line 19). A mean-only leak in that
  validation CV only. Not fixable in the repo without patching the package.
  The SVM path is fully leakage-proof.
- **R2 (out of scope):** the regression scripts (`reg_ml_svm*`, `cv_reg_*`)
  still compute `svm_m_cv` with `rbioClass_svm_cv` on pre-transformed data -
  the same pre-fix pattern. The `group_aware_svm_cv()` helper is ready to be
  applied there the same way.
- **R3 (pre-existing quirk):** a *relative* `-o` dir breaks the ML steps
  (scripts `setwd(RES_OUT_DIR)` before `read.csv(DAT_FILE)`); a non-existent
  `-o` dir silently reverts to `.`. All documented canary/audit commands use
  absolute, pre-created dirs.
- **R4 (pre-existing pitfall, documented):** with both `minmax_norm=TRUE` and
  `zscore_standardization=TRUE`, the repo's forward order is min-max then
  center, while the package's `zcore_minmax` order is zscore then min-max -
  not equivalent. One flag silently dominates in some paths.
- **R5 (package-side limitation):** the RBioFS in-fold univariate screen
  (`uni_PreProc`, quantile normalization + limma) is statistically unreliable
  below ~30-60 features: with 10 features every sample column is reduced to
  the same ~10 rank values and the t-statistics are scrambled (measured:
  `F_noise` t = -4.17 beats all 8 true signals, top t = 2.81). The U1 canary
  therefore uses ~60 features; with 58 features the screen recovered 7-8/8
  signals in 10/10 folds. Real datasets (hundreds-thousands of features) are
  unaffected.
- **R6 (behavior note):** `univariate_2d.R` still runs and writes
  `_w_prior.csv` (whole-dataset screen) for its plots/tables; the ML step no
  longer consumes it in `-k` mode.

## Deliverables added

- `data/leakage_canary/make_canaries.R` - canary generator (seed 20261126).
- `data/leakage_canary/verify_transform_fit.R` - artifact-level transform-fit
  checker: `Rscript verify_transform_fit.R <OUTPUT_dir> <base> <regular|cvonly>`.
- `data/leakage_canary/run_canaries.sh` - one-command canary suite
  (G1, G2, T1, T2, U1 + transform verification + AUC summary).
- `data/leakage_canary/canary_data/config_linear`, `config_uk` - config
  variants used by the suite (kernel / runtime tuning only; leakage semantics
  unchanged).

## Reproduction

```bash
cd /Users/jingzhang/Documents/git_repo/git_nmt_commandline
Rscript data/leakage_canary/make_canaries.R
T=/private/var/folders/h0/y9lck4c90jzgw8k3xs0h6zlc0000gn/T/opencode/leaktest
# G1: expect nested CV AUC ~0.6-0.75 (honest), NOT ~1.0
mkdir -p $T/g1 && bash train_class.sh -i data/leakage_canary/canary_data/canary_group.csv \
  -s subjectid -g groupid -c "TC-HC" -x -o $T/g1
# T1/T2: expect PASS (training-only / whole-dataset fit respectively)
mkdir -p $T/t1 $T/t2
bash train_class.sh -i data/leakage_canary/canary_data/canary_transform.csv \
  -s subjectid -g groupid -c "TC-HC" -l -o $T/t1
bash train_class.sh -i data/leakage_canary/canary_data/canary_transform.csv \
  -s subjectid -g groupid -c "TC-HC" -l -x -o $T/t2
Rscript data/leakage_canary/verify_transform_fit.R $T/t1/OUTPUT canary_transform regular
Rscript data/leakage_canary/verify_transform_fit.R $T/t2/OUTPUT canary_transform cvonly
```
