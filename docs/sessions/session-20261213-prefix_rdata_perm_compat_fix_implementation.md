# Pre-fix RData perm compatibility fix: verified and implemented in RBioFS

Date: 2026-12-13
Task: verify the fix plan in
`docs/sessions/session-20261213-prefix_rdata_perm_compat_assessment.md`,
implement it, test thoroughly, and document.
Target repo: `~/Documents/git_repo/git_RBioFS` (nightly). Implementation
session note: `git_RBioFS/docs/sessions/session-20261213-perm_legacy_guard_and_method_passthrough.md`.

## Plan verification (all anchors confirmed against the code)

- Guard insertion points exist as specified: the `model.type` check in
  `rbioClass_plsda_perm()` (`R/rbioClass_plsda.R`) and in `rbioReg_plsr_perm()`
  (`R/rboReg_plsr.R`), the latter followed by the `perm.method <- "by_y"`
  binding from the same-day verbose fix (`b6a7481`).
- Finding B reproduced live against the pre-fix installed build: trace
  capture showed the perm refits called `rbioClass_plsda()` with the default
  `method = "simpls"` while the stored object carried `oscorespls`.
- Legacy discriminator validated on real artifacts: `is.null(object$centerX$zscore)`
  is TRUE for all four pre-fix RData files and FALSE for freshly fit current
  models (current code always stores a `zscore` field, including the
  center-only hand-built params branch).
- `object$method` always present on `pls::plsr` objects (kernelpls
  round-trip verified), so the pass-through needs no NULL guard.
- One plan deviation, forced by the calendar: the plan says "version bump per
  the nightly `0.8.4-<YYYYMMDD>` rule", but `0.8.4-20261213` was already
  bumped earlier the same day (`b6a7481`), so the bump was a no-op; recorded
  in the implementation session note.
- Test-runner gotcha found before writing tests: `Rscript RBioFS/tests/testthat.R`
  fails with "No test files found" from the repo root; the suite must be run
  from `RBioFS/tests/`.

## Implementation (RBioFS repo, uncommitted per policy)

1. Legacy-object guard (`warning()`, no `stop()`) in both perm functions when
   `is.null(object$centerX$zscore)`: message covers the pre-fix leaky
   whole-dataset validation CV, the protocol mixing with the per-segment perm
   null, the uninterpretable p-value, and the retrain recommendation.
2. `method = object$method` added to all three perm refit closures (two
   classification, one regression); adjacent comments and roxygen `@details`
   updated; `man/` regenerated with roxygen2.
3. New test file `RBioFS/tests/testthat/test-perm_legacy_object_guard.R`
   (P1-P5, 19 expectations): legacy warning fires and results are still
   produced (classification + regression); no warning on current objects;
   trace-captured refits confirm the stored non-default method
   (`kernelpls`) is passed through; T4-mirror refit equality at 1e-10.
   Test-authoring gotcha: `trace()` tracers evaluate under namespace
   scoping, so a capture environment local to the test is invisible to the
   tracer; the capture had to live in `.GlobalEnv` under temp names.
4. README update-log entries under the nightly `(ADDED)` block per the
   hierarchy conventions (guards among non-bug entries; "A bug fixed ..."
   entries at the bottom of their subsections).
5. Annotation: dated pointer line appended to the 20261209 note's
   "Not done / follow-ups" bullet in this repo (append-only).

## Testing and verification

- Full suite: baseline (pre-fix build) FAIL 0 / PASS 321; post-fix FAIL 0 /
  PASS 340, exactly +19 new expectations, stable across two full runs.
- WARN 14 -> 16 investigated per-file: all 16 warnings sit in pre-existing
  SVM/zscore test files (reg_group 7, uni_pcutoff 5, plsda_zscore_minmax 2,
  svm_uni_log2trans 2); zero in any perm file, so the delta is not from this
  change (RF-dependent test nondeterminism is the likely source).
- Real-artifact gate (plan 7b): `rbioClass_plsda_perm(perm.method = "by_y",
  nperm = 4, serial)` against all four pre-fix RData files: legacy warning
  fired in every run, `rbiomvr_perm` output produced every time, and refit
  method captured as the stored `oscorespls` (not `simpls`). The first file's
  p-values (0.6 / 0.4) match the assessment's baseline numbers, so the
  protocol behavior itself is unchanged; only the warning and the refit
  algorithm are new.
- Regression smoke (plan 7c): `rbioReg_plsr_perm()` on a fresh current model
  ran with no warning; refit method `simpls` (the stored default) passed
  through.
- Scratch scripts kept under
  `/private/var/folders/h0/.../T/opencode/` (`trace_probe.R`,
  `verify_prefix_perm.R` + logs, `prefix_perm_verify/` CSVs).

## Follow-ups

- Neither repo committed (policy: commits only on request).
- Out of scope per plan: recomputing the original statistic for legacy objects
  under the new protocol; perm signature changes; SVM paths.