# Session 2026-12-17 — Phase 2 execution summary: silent-correctness fixes in classification training

## Metadata

- **Date:** 2026-12-17
- **Plan:** `docs/sessions/session-20261217-phase2_silent_correctness_fix_plan.md` (verified against the tree before execution; §10 holds the full per-batch execution addendum, deviations D-1..D-13 + D8, red baselines, and the acceptance-gate record)
- **Upstream:** Phase 2 of `docs/sessions/session-20261215-classification_bug_fix_roadmap.md`; findings per `docs/sessions/session-20261215-classification_bug_assessment.md` (addendum appended there for N-P2-1 and the B-N5 refutation)
- **Branch:** `nightly`, local commits only, nothing pushed
- **Outcome: Phase 2 COMPLETE.** All 8 steps committed; acceptance gate PASS on all 6 checks (§6 of the plan).

## What was fixed (findings → commits)

| Commit | Batch | Findings | One-line summary |
|---|---|---|---|
| `70517f4` | Step 0 | — | Canary harness: GC1-GC7 entries + data, red baselines recorded on the pre-fix tree; legacy suite baseline 14/14 green |
| `c67aa89` | 2c | S-M9, N-P2-1, S-L7 slice | Sentinels (`fs_failure`, `conflicting_sampleid`) emitted on stdout after `sink()` closes; both training shells detect them by `grep -qx`; `conflicting_sampleid` now checked in all modes |
| `e0b8a96` | 2a | M-F1, B-N5 (D4 warning), D3 | `sampleIds` into all four final-model `rbioClass_svm()` fits; **D8**: `n_cores >= 2` forced when repeated sampleids exist (e1071mc ignores `sampleIds` single-core); perm row-level + boot-tuning warnings |
| `2580eb5` | (2b support) | — | GC2 canary-data repair: 5-feature set collapsed under the package's in-fold quantile normalization; regenerated as 60 count-like features, red baseline re-recorded on the stashed pre-fix tree |
| `52b8cc0` | 2b | M-F2, R-M16 | Regular-mode nested CV consumes raw data with explicit `zscore`/`minmax`/`center.scale` flags (D5), mirroring the CV-only twin; the `zscore + log2 + -u` fs_failure-by-design death is gone |
| `4710453` | 2d | B-N3, R-H4, R-M3, R-M4/M-F8 | `CONFIG_LIST$SVM_PERM_METHOD` one-token crash fix; `<<-` in nofs AUC handlers; tryCatch around nofs ROC blocks; save-list objects pre-initialized on all paths |
| `8b98228` | 2e | M-F3, B-N6 | Name-based per-class AUC extraction at all six `svm.roc_object[[i]]` sites; `factor(tr_i$y)` per-fold levels in `group_aware_svm_cv` (classification branch only; regression branch byte-identical) |
| `b0ab590` | 2f | R-H5 | `sampleid` excluded from the single-feature `svm_rf_selected_features` in both FS scripts |
| `8df40c4` | 2g | B-N11 | `random_state=0` is a legal seed (`!is.na()` guard; also fixes the latent `if (NA)` error); classification config-template comments updated |

## Orchestrator decisions made during execution

- **D8 (user-approved):** extend 2a to force `n_cores = max(CORES, 2)` when repeated sampleids exist. Evidence: `e1071mc::svm_mc.default` drops `sampleIds` on its `n_cores <= 1` branch (package reported 0.977 vs manual group CV 0.776), so 2a alone was inert on the default single-core path. GC1 re-enabled as verdict-gated: internal-CV accuracy 0.84375 (pre) → 0.75 (post), honest group level.
- **GC2 data repair (D-9):** option (a) — regenerate with 60 features, re-record red via stash round-trip, separate `test(canary)` commit before the 2b fix commit.
- **GC3 repair (D-12):** e1071mc empty-test-fold defect (package bug, ~35% crash at 15 groups × k=8) recorded as a package follow-up, NOT worked around in repo code; `canary_gc3.csv` regenerated with 30 subject groups so the scramble-red mechanism survives structurally (k kept at 8). Red re-recorded via stash round-trip; green: A=1.0, B=0.674, C=0.682.
- **Deferrals (stop-and-report honored, no scope expansion):**
  - **N-2f-1** — single-feature FS train→predict still fails downstream (`pred_classif.R:72-73` drops the single feature to a vector; `rbioClass_svm_predict` hard-stops on the ncol mismatch). Prediction-path file; belongs to Phase 3 (R-M11 family).
  - **N-2g-1** — `plsda_val_svm.R:99` / `cv_plsda_val_svm.R:100` carry the identical falsy-zero `if (RANDOM_STATE)` pattern; a garbage `random_state` now survives the ML step but crashes the PLS-DA step. Same one-line fix applies; deferred (PLS scripts were never in Phase 2 staging scope).
  - **Regression-track backlog** — falsy-zero pattern at `reg_ml_svm*.R:103`, `cv_reg_ml_svm*.R:103`, `reg_plsr_val_svm.R:99`, `cv_reg_plsr_val_svm.R:99` + the two regression template comments.

## Acceptance gate (plan §6) — PASS, recorded in the plan's §10

1. GC1-GC7 (8 entries) all green on the final tree; all pre-existing canaries green: G1, G2, T1, T2, U1, RG1-RG3, `verify_transform_fit.R` PASS ×2, smoke P0-P5 all PASS.
2. Red baselines recorded for every new canary (plan §10).
3. `bash -n` clean; all touched R files parse.
4. Regular FS + nofs CV-only end-to-end on `canary_group.csv` with prediction smoke passing.
5. Wording drift: only allowed categories plus two report-only items (R-M3 handler message; `na.rm=TRUE` printing a number instead of `NA` for missing folds).
6. README version-history entry folded into `0.5.3-20261217`.

Key stability numbers: RG RMSE 1.1603/1.1110/1.2044 **bit-identical** to baseline (regression branch untouched); U1 final-CV 0.9344 vs 0.9328 baseline (+0.0016, RNG-stream variance from 2a/D8, honesty holds); G1/G2 at their post-2a gated values.

## Package follow-ups (RBioFS / e1071mc)

> **Status update 2026-12-18: all four items RESOLVED** (verified and closed in
> `docs/sessions/session-20261218-phase2_package_followups_verification_and_d4_retirement.md`).
> RBioFS 0.8.4-20261218 (items 1, 2, 4) and e1071mc 1.7-20-20261218 (item 3)
> are implemented, tested, and installed; the D4 warning blocks in the four
> classification ML scripts are re-gated to legacy RBioFS installs only.

1. `rbioClass_svm_perm` should accept/forward `sampleIds` into its refits so the permutation null is group-aware (D4 warning stands until then). **RESOLVED** in RBioFS 0.8.4-20261218 (subject-level `by_y` permutation, ids/`stratify`/`n_cores` refit forwarding; spec: `git_RBioFS/docs/sessions/session-20261218-perm_group_aware_shap_seed_implementation.md`). D4 warnings re-gated in this repo (legacy-only).
2. `rbioClass_svm` could persist `sampleIds` on the model object to make (1) trivial. **RESOLVED** (already persisted as `m$sampleIds`; confirmed on the installed 0.8.4.20261218 build; perm resolves ids from the object, so no NMT call-site change was needed).
3. e1071mc `.svm_mc_cross_validate` must handle empty test folds in the group-aware path (crash: `predict.svm` on 0 rows); residual risk for real runs with repeated sampleids and small `svm_cross_k` relative to group count. **RESOLVED** in e1071mc 1.7-20-20261218 (empty folds detected in the parent, NA placeholders spliced, one warning; spec: `e1071mc/docs/sessions/session-20261218-empty-cv-fold-fix_execution.md`); installed and `tests/svm_mc_cv.R` 17/17 PASS re-verified against the installed build on 2026-12-18.
4. `rbioClass_svm_shap_aggregated` errors on `randomState = NA` and converts 0→NULL (unseeded SHAP RNG), conflicting with D6; the repo's existing tryCatch contains it. **RESOLVED** in RBioFS 0.8.4-20261218 (0 legal, NA tolerated, garbage stops); NMT call sites keep their tryCatch and pass `randomState` unchanged, as planned.

## Files

- Execution record: plan doc §10 (per-batch sections + gate section), committed with this summary.
- Assessment addendum: `session-20261215-classification_bug_assessment.md` (N-P2-1, B-N5 refutation, D8/e1071mc note).
- README: `0.5.3-20261217` entry extended with the Phase 2 batch.