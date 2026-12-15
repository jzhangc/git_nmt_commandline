# Regression nested CV / final-CV group awareness: implementation session summary

Date: 2026-12-06/07
Task: assess and implement the recommendation in
`docs/sessions/session-20261206-reg_nested_cv_group_awareness_plan.md` (section 3 prompt),
make the regression SVM pipelines leakage-proof and group-aware, and verify.
Predecessor audits: `docs/sessions/session-20261128-leakage_group_awareness.md`
(classification), `docs/sessions/session-20261130-k_option_deprecation.md` (residual R2).

## 1. Feasibility assessment (confirmed before implementation)

All plan claims were re-verified against the repo state:

- All four regression scripts carried the pre-audit pattern at the cited line
  numbers (base `rbioClass_svm_ncv_fs` without `sampleIds`; `svm_m_cv` via
  `rbioClass_svm_cv` on pre-transformed data; whole-dataset transform before
  the nested CV in the two `-x` scripts).
- `group_aware_svm_cv()`/`make_cv_folds()` were classification-only exactly as
  described (factor coercion, accuracy metric, y-stratified folds that collapse
  to one fold for continuous y).
- Installed RBioFS `_v3` exposes `sampleIds`/`zscore`/`minmax`/`center.scale`;
  `rbioClass_svm`'s formal is `n_cores` (confirming the singular-form bug).

One plan claim was FALSE in a way the plan's risk table anticipated but
underestimated: RBioFS `_v3`'s sampleIds label-conflict guard was
classification-only in practice (see section 3, blocker 2). The plan's
"package side is ready" verdict held for the fold-assignment machinery
(`.assign_group_folds_simple()`) but not for the input validation in front of
it.

## 2. Changes implemented (NMT repo)

| File | Change |
|---|---|
| `data/leakage_canary/make_canaries.R` | Canary 4: `canary_reg_group.csv` (40 subjects x 4 rows; continuous subject-level outcome, subject RE sd 1 + within-subject noise sd 0.25; 16-bit fingerprint + F_sig + F_noise + 48 noise = 66 features). Honest group-aware RMSE ~1.03; row-level leak ~0.25. |
| `R_files/dat_transform.R` | `make_cv_folds()`: regression branch (balanced random folds; group-level for repeated sampleids), gated on `is.numeric(y)`; classification path untouched. `group_aware_svm_cv()`: `is_reg` branch (no factor coercion, per-fold RMSE in the `accuracy` fields, `model.type`/`metric` fields). Plus a post-verification fix: `droplevels()` is no longer called on numeric y (blocker 1, section 3). |
| `R_files/reg_ml_svm.R` | `training_raw` captured (incl. `sampleid`, before the split block's `[, -1]` drop); nested CV -> `rbioClass_svm_ncv_fs_v3` + `sampleIds`; `svm_m_cv` -> `group_aware_svm_cv` on raw training data with per-fold RMSE reporting; `error_flag <- NA` + F5 guard; `n_core` -> `n_cores`. |
| `R_files/reg_ml_svm_nofs.R` | `training_raw`; `svm_m_cv` -> `group_aware_svm_cv(dfm = training_raw)`; `n_core` -> `n_cores`. |
| `R_files/cv_reg_ml_svm.R` | Whole-dataset transform moved from before the nested CV to right before the final-model fit (`ml_dfm_raw` kept); nested CV -> `_v3` + `sampleIds` + explicit `zscore`/`minmax` with `center.scale = isTRUE(tr$minmax) \|\| isTRUE(tr$zscore)`; `svm_m_cv` -> `group_aware_svm_cv` on raw data; F5 guard; `n_cores = CORE` -> `CORES` (latent undefined-variable crash). |
| `R_files/cv_reg_ml_svm_nofs.R` | `ml_dfm_raw`; transform block kept in place (no nested CV in this variant); `svm_m_cv` -> `group_aware_svm_cv(dfm = ml_dfm_raw)`; section comment updated. |
| `data/leakage_canary/run_canaries.sh` | `run_reg()` helper; RG1 (`-l -x`), RG2 (`-u -x`), RG3 (regular) entries driving `train_reg.sh` on the regression canary; RMSE summary block. |
| `AGENTS.md`, `README.md` | Residual-leakage paragraph updated (regression no longer pending); changelog entries. |

Deviation from the plan's literal step 2a/3a (noted there and in code): the
plan said `training_raw <- training` after the split block, but the regression
split block drops `sampleid` (`training <- training[, -1]`), which
`group_aware_svm_cv()` requires. `training_raw` is therefore captured inside
the split block, before the drop (both repeated- and unique-id branches). The
classification twins need no such adjustment because their `training` keeps
`sampleid`.

Also added beyond the plan's literal text (required by the plan's own
verification steps 6a/V2-V4): the four regression scripts now `cat()` the
per-fold RMSE vector and the mean/sd/sem summary into
`*_svm_results.txt` inside the CV-modelling sink, so the canary suite and
humans can read the regression CV estimate from the results file (the
classification path gets equivalent lines from the ROC display functions;
regression has no such consumer).

## 3. Blockers found during verification and their fixes

1. **`droplevels()` on numeric y** (NMT, introduced by this change):
   `group_aware_svm_cv()` called `droplevels(dfm$y)` unconditionally; for
   continuous y this is an `UseMethod` error, killing RG1/V2 before the model
   save. Fixed: `y <- if (is_reg) dfm$y else droplevels(dfm$y)`.
2. **RBioFS `_v3` classification-only label-conflict guard** (package):
   `rbioClass_svm_ncv_fs_v3()` ran the "same sample ID must share one class
   label" check unconditionally, so any regression dataset with within-subject
   outcome variance aborted with `fs_failure` before the (working) regression
   group-fold branch could run. This blocked V3/V4/RG2/RG3. Fixed in
   `~/Documents/git_repo/git_RBioFS` (user-approved, mirroring the D1
   pcutoff-fix precedent): the check now runs only when
   `model_type == "classification"`, matching the already-gated checks in
   `rbioClass_svm()` and the ncv_fs/v2 wrappers. Version bumped to
   0.8.3-20261207; regression test added
   (`tests/testthat/test-rbioClass_svm_ncv_fs_v3_reg_group.R`: within-group-
   variance regression + sampleIds completes with group-consistent folds and
   finite per-fold RMSE; the classification conflict stop still fires).
   Package test suite after the fix: **FAIL 0 / PASS 176** (baseline 170 PASS).

## 4. Verification results (V0-V7)

T = `/private/var/folders/h0/y9lck4c90jzgw8k3xs0h6zlc0000gn/T/opencode/regcv`

| Check | Result |
|---|---|
| V0 helper unit | PASS: unique ids -> 4/4/4/4/4 per fold; repeated ids -> one fold per subject, no group split; 200-draw mean 1 subject/fold (5 subjects, k=5). |
| V1 old-path evidence | see section 5. |
| V2 cv-only nofs (RG1) | PASS: exit 0; `Group-aware CV folds: ON (sampleid-level)`; final CV RMSE **1.1603** (sd 0.2791, sem 0.0883); permutation p = 0.01. |
| V3 cv-only `-u` (RG2) | PASS: exit 0; nested CV all 10 iterations, group-aware fold assignment ON (40 unique groups); nested CV RMSE best **1.0795** (total 1.3824); final CV RMSE **1.1110** (sd 0.3211). In-fold screen selected fingerprint features (expected: they are the strongest within-fold predictors; whole subjects held out, estimate stays honest). 3/10 iterations skipped rRF-FS via the designed skip path when the in-fold screen collapsed to <=1 feature on tiny fold-train sets (noise-heavy canary; graceful, non-fatal). |
| V4 regular (RG3) | PASS: exit 0; nested CV on 32 training subjects, all 10 iterations clean; nested RMSE best **1.1894**; final CV RMSE **1.2044** (sd 0.2216). |
| V5 transform artifact | PASS both modes (zscore-only config): CV-only `dat_transform_param$fmean` == whole-dataset column means of raw `_2D.csv` to machine precision; regular == training-rows-only means (diff <= 4e-17), and provably not the whole-set fit (whole-set F_fp05 mean 0.45 vs persisted 0.46875). Note: the stored convention is `fmean = colMeans(fit rows)`, subtracted at apply time. |
| V6 real-data smoke | PASS both modes on `working_el_rev2_effort.csv` (effort ordinal-encoded 0-3; 174 rows / 48 unique subjectids — the dataset has repeated ids, so group-aware folds are ON, correcting the plan's "unique sampleids" premise): regular exit 0, final CV RMSE **1.0452** (sem 0.0643); cv-only exit 0, final CV RMSE **0.9041** (sem 0.1134); model RData with `dat_transform_param`; `svm_m_cv` reports `model.type = "regression"`, `metric = "rmse"`. |
| V7 classification gate | PASS on every entry, matching the 2026-11-28 doc: G1 nested AUC **0.61875** (final CV 0.775); G2 completes (0.875); T1 PASS (training-only fit); T2 PASS (whole-dataset fit); U1 nested AUC **0.8984**, F_subj not selected in any iteration. |

## 5. V1 old-path leak evidence

V1 (base `rbioClass_svm_ncv_fs`, row-level outer folds, `univariate.fs =
FALSE`, radial kernel, on `canary_reg_group.csv`; RBioFS 0.8.3-20261207,
the fold machinery is unchanged by the package fix):

- per-fold nested CV RMSE: `1.0049 1.1232 0.4027 0.7596 0.6353 0.6899 0.6543 0.6084 0.8029 0.7602`
- summary (mean/sd/sem): **0.7442** / 0.2037 / 0.0644

vs the new group-aware path on the same canary: nested CV best RMSE 1.0795
(V3) / 1.1894 (V4) and final-CV RMSE 1.1110-1.2044; honest theoretical level
~1.03. The row-level path underestimates the generalization error by 32-45%,
with individual folds collapsing toward the within-subject noise floor (0.40)
whenever fingerprint rows of held-out subjects land in the training side.
The plan anticipated a collapse to ~0.25-0.5; the measured mean is milder
(0.74) because the rRF-FS-selected feature subset and the RBF kernel only
partially interpolate the 16-bit subject code — the direction and mechanism
of the leak are as predicted, the magnitude is kernel/subset-dependent.
Object saved at `$T/v1_workdir/v1_oldpath_obj.rds`; log
`$T/v1_oldpath_rerun.log`.

## 6. Behavior changes (release-note summary)

As documented in plan section 4: regression CV estimates are now honest
(previously inflated for repeated-sampleid data); `svm_m_cv` regression
`accuracy` fields hold per-fold RMSE with new `model.type`/`metric` fields
(no in-repo consumer; prediction unaffected); CV-only regression `_dl.csv`
and heatmap exports now carry raw selected-feature values (matching the
classification CV-only behavior); `dat_transform_param` semantics unchanged
(regular = training-only fit, CV-only = whole-set fit).

## 7. Residuals and follow-ups

- RBioFS changes (section 3, blocker 2) are committed to neither repo yet at
  the time of writing; NMT changes likewise uncommitted pending review.
- V3's fold-skip behavior when the in-fold screen collapses to <=1 feature on
  tiny fold-train sets is pre-existing designed behavior, not introduced here.
- Unchanged residuals from the plan's section 6: PLS-DA/PLSR validation
  package-side leak (R1), `CVUNI=FALSE` conn slowness, stale `-k`/`_w_prior`
  wording in `data/test_util.sh` and `data/docs/*.html`.
- `R_files/experimental.R` still carries the pre-audit pattern; out of scope
  (do-not-rely-on stub per AGENTS.md).