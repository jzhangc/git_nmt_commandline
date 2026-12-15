# CV-only PLS-DA/PLSR validation leak (residual R1): implementation and verification

Date: 2026-12-09
Scope: implements the fix planned in
`docs/sessions/session-20261209-cv_only_plsda_val_leak_fix_plan.md` (same day), in the
RBioFS package (`~/Documents/git_repo/git_RBioFS`, nightly branch) and this
repo. Plan verdict re-verified against source before implementation; all four
root-cause claims (RC1 whole-dataset z-score hardcodes, RC2 `segments.type`
drop, broken perm field refs, repo pre-z-score lines) matched the code exactly.

## What was implemented

### RBioFS package (0.8.4-20261208 -> 0.8.5-20261209)

- **Change 1** (`R/rbioClass_plsda.R`): modeling input is now center-only
  (`center_scale(x, scale = FALSE)$centerX`); both `plsr` calls use
  `scale = scale, center = TRUE`; CV branch passes `segment.type =
  segments.type` (singular — the `mvrCv` formal, RC2 fix); dead
  `segments.type <- NA` line deleted; `out_model$centerX` keeps its old
  whole-dataset transform semantics (API compatibility for `roc_auc` newdata
  centering and external consumers).
- **Change 2** (`R/rboReg_plsr.R`): identical pattern.
- **Change 3** (permutation twins): `rbioClass_plsda_perm` (both `by_*_func`
  closures) and `rbioReg_plsr_perm` refit on `object$inputX` with
  `scale = object$centerX$scale` (protocol-consistent full fit + per-segment
  CV); broken `object$out_model$validation_segments_type` references fixed to
  `object$validation_segments_type`; roxygen "Data for permutation..." lines
  and inline NOTE comments updated. The pre-existing `rbioReg_plsr_perm`
  verbose-branch `perm.method` bug was left untouched (out of scope per plan).
- **Roxygen** (`@details`, `@return centerX`): new per-segment semantics
  documented in both main functions; `man/` regenerated with roxygen2.
- **New tests** (`tests/testthat/test-rbioClass_plsda_leakfree_cv.R`, T1-T6):
  classification CV PRESS == manual per-segment train-only z-score (1e-8);
  regression twin; artifact invariance vs the legacy
  `plsr(scale=FALSE, center=FALSE)` path; perm refit protocol reproduces the
  original fit; `segments.type` honored (`interleaved`, `consecutive`,
  compared against `pls:::cvsegments`); LOO PRESS == manual leave-one-out
  z-score. All use `sweep()` centering (the RC3 column-major recycling
  pitfall is documented in the test header). T4 runs the perm call in
  `tempdir()` (the perm function writes intermediate CSVs to the working
  directory; without this the test polluted `tests/testthat/`).

### Repo (git_nmt_commandline)

- `R_files/cv_plsda_val_svm.R`, `R_files/cv_reg_plsr_val_svm.R`: the
  whole-dataset pre-z-score line (`x <- center_scale(x)$centerX`) deleted;
  raw `svm_m$inputX` feeds `rbioClass_plsda`/`rbioReg_plsr` directly, with a
  comment noting RBioFS >= 0.8.5 applies both transforms internally. No
  other `center_scale` references remain in either file.
- `AGENTS.md`: "Known residual leakage" paragraph replaced with "Leakage
  status ...": residual R1 marked FIXED (RBioFS 0.8.5-20261209); full
  classification + regression SVM/PLS paths stated leakage-proof and
  group-aware. No other AGENTS.md reference to the PLS-DA validation leak.
- `README.md`: changelog entry `0.5.x-20261209` added.

## Corrections to the plan found during implementation

1. **T3 prediction-equality claim was wrong.** The plan expected the fixed
   path's predictions `(newx - meanX)/columnSD %*% coef + Ymeans` to equal
   the legacy `scale(newx) %*% coef` within 1e-10. Measured: they differ by
   exactly the legacy object's missing intercept. The legacy path
   (`center = FALSE`) stores `Ymeans = 0` and its predictions carry no
   intercept (training-row fitted values sit at `Y - colMeans(Y)`); the fixed
   path stores the one-hot column means (`Ymeans = 0.5` for balanced 2-class,
   `mean(y)` for regression) and adds them as intercept, so absolute
   predictions are **calibrated** to the target scale. Rankings, AUC, scores,
   VIP and coefficients are unchanged (constant per-response-column shift).
   T3 as implemented asserts: coefficients equal (1e-10); the two prediction
   paths differ by exactly `Ymeans`; the fixed-path manual predictions
   reproduce the object's own `fitted.values`. The plan's Verdict 4 phrase
   "predictions ... unchanged" should be read as "coefficients/scores/AUC
   unchanged; absolute `predict()` values gain the intercept calibration".
2. **T3's legacy formula `scale(newx)` is not comparable.** Base `scale()`
   re-standardizes a new batch by its own column stats, not the training
   fit. The test transforms both paths with the training-fit statistics (as
   `rbioClass_plsda_roc_auc` does via `object$centerX`).
3. **T4's refit must pass `method`.** `rbioClass_plsda` defaults to
   `method = "simpls"`; the plan's T4 refit omitted it, which would compare
   `simpls` coefficients against an `oscorespls` model. The test passes
   `method = m$method`.
4. **Plan V3's dataset command is invalid.** `data/2_tabular/working_el_rev2_effort.csv`
   has a categorical `effort` column ("none"/"low"/"medium"/"high", read as
   character), so `train_reg.sh -y effort` exits with the designed
   "outcome variable is not numeric" error (the plan's comment "effort is
   numeric (0/1)" does not match the current file). V3 was run with the
   proven RG1 canary invocation instead
   (`canary_reg_group.csv -s subjectid -y score -l -x`), which exercises the
   same CV-only regression path end-to-end.

## Verification evidence

Scratch dir: `/private/var/folders/h0/y9lck4c90jzgw8k3xs0h6zlc0000gn/T/opencode/plsdafix/`.

| Gate | Result |
|---|---|
| Package suite (post-fix, full) | 0 FAIL / 14 WARN / 248 PASS (baseline 226 PASS / 14 WARN; +22 expectations from T1-T6) |
| Installed build | 0.8.5.20261209; deparse shows center-only X, `scale = scale, center = TRUE`, `segment.type = segments.type`, perm refits on `inputX` |
| V1 old build (pre-fix install) | max\|PRESS - manual A (whole-data z as-is)\| = 1.4e-14 (leak confirmed) |
| V1 new build | max\|PRESS - manual B (per-segment z)\| = 1.1e-14 (leak gone); manual A mismatch 2.7e+01 |
| V1 artifact invariance | max\|coef old - new\| = 2.2e-16 |
| V2 classification canary (`train_class.sh ... -l -x`, `canary_group.csv`) | exit 0; stored `plsda_m_optim` validation PRESS == manual per-segment at 7.1e-15 |
| V3 regression canary (`train_reg.sh ... -l -x`, `canary_reg_group.csv`) | exit 0; stored `plsr_m_optim` validation PRESS == manual per-segment at 2.8e-14 |
| V4 classification old-vs-new | coefficients (shared comp 1) equal at 6.0e-16; selected ncomp changed 1 -> 2 (honest RMSEP curve: leaky PRESS ~59.9 vs honest ~20.1; documented by-design change under `1err` selection) |
| V4 regression old-vs-new | ncomp unchanged (2); coefficients equal at 3.6e-16 |
| Permutation sanity (canary, signal present) | classification p = 0.001 both builds (original RMSEP 0.61 -> 0.34); regression p = 0.001 both builds (1.014 -> 0.966); RMSEP values shift by design, significance unchanged |

V5's null-dataset half was skipped (optional per plan; T4 covers perm
protocol consistency at unit level and the signal canary confirms p < 0.05).

## Known behavior changes (by design)

- Validation RMSEP/adjCV values change (honest per-segment transform;
  direction data-dependent — lower in both canaries here).
- Selected `ncomp` (hence `plsda_m_optim`/`plsr_m_optim` dimensionality) can
  change when the RMSEP curve crosses differently; observed once (classification
  canary 1 -> 2).
- Permutation statistic values change (protocol-consistent per-segment CV).
- Absolute `predict()` values gain the `Ymeans` intercept (calibration fix,
  constant per response column; ranks/AUC unchanged). See correction 1.
- Multi-class edge (>= 3 classes with `ncomp < nclasses - 1`): possible
  component re-rotation vs pre-fix models, per the plan's Notes. All repo
  canaries are 2-class; not re-tested here.

## Not done / follow-ups

- Neither repo was committed (per repo policy, commits only on request).
  Changed files: RBioFS `DESCRIPTION`, `R/rbioClass_plsda.R`,
  `R/rboReg_plsr.R`, 4 `man/*.Rd`, new test file; repo `AGENTS.md`,
  `README.md`, `R_files/cv_plsda_val_svm.R`, `R_files/cv_reg_plsr_val_svm.R`.
- `rbioReg_plsr_perm` verbose-branch `perm.method` bug remains (pre-existing,
  unreachable with `verbose = FALSE`).
- Pre-fix saved model RData: new perm code is consistent with old objects
  (`centerX$scale` exists; refit on raw `inputX` reproduces the old full
  fit), per the plan's compatibility note. Not exercised against a real
  pre-fix RData in this session beyond the V4 old-build runs.
  - (2026-12-13) Assessed against all four real pre-fix RData files
    (`session-20261213-prefix_rdata_perm_compat_assessment.md`): field-level
    compatibility holds, but the exercise surfaced two defects (silent
    protocol-mixed p-values; perm refits omitting `method`). Both fixed in
    RBioFS (legacy-object `warning()` guard + `method = object$method`
    pass-through in both perm functions; see
    `git_RBioFS/docs/sessions/session-20261213-perm_legacy_guard_and_method_passthrough.md`).