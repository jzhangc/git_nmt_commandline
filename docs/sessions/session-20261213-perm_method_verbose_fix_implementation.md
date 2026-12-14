# `rbioReg_plsr_perm` verbose-branch `perm.method` bug: fix plan verified and implemented

Date: 2026-12-13
Follows: `docs/sessions/session-20261213-rbioReg_plsr_perm_verbose_bug_assessment_and_fix_plan.md` (assessment + implementation prompt)
Implementation: RBioFS repo (`~/Documents/git_repo/git_RBioFS`), version `0.8.4-20261213`
RBioFS-side note: `git_RBioFS/docs/sessions/session-20261213_perm_method_verbose_fix.md`

## Outcome

The 2026-12-13 fix plan was verified claim-by-claim against the RBioFS source and the installed 0.8.4-20261210 build, found accurate, and implemented as written. All verification gates pass. **No changes were needed or made in this repo** (both nmt callers pass `verbose = FALSE` and are unaffected; `z_legacy/` untouched).

## Plan verification (before implementing)

Every factual claim in the assessment doc was confirmed:

- `rbioReg_plsr_perm()` signature (R/rboReg_plsr.R L419-423) has no `perm.method` argument; `verbose` defaults to `TRUE`.
- The verbose progress message (L478) references `perm.method`, an unbound name: hard error `object 'perm.method' not found` on any default call.
- The output list (L525) hardcodes `perm.method = "by_y"`; the function implements exactly one closure, `by_y_func` (label permutation).
- `RBioFS.Rcheck/00check.log:370` carries the NOTE `rbioReg_plsr_perm: no visible binding for global variable 'perm.method'`.
- README changelog style, DESCRIPTION version (0.8.4-20261210), the model test file (`mk_plsr_data()`, P2b), and the version-convention session doc all exist as cited. (Minor location correction: the README lives at the `git_RBioFS` repo root, not inside `RBioFS/`.)

## Changes applied (RBioFS repo only, uncommitted)

1. `RBioFS/R/rboReg_plsr.R`: local binding `perm.method <- "by_y"` added after the argument checks in `rbioReg_plsr_perm()`; the L478 message unchanged; the output list now uses `perm.method = perm.method` (single source of truth, value identical). Signature, `by_y_func`, and all other functions untouched. The rejected-argument alternative from the plan was not used.
2. `RBioFS/tests/testthat/test-rbioReg_plsr_perm_verbose.R` (new): V1 asserts a default-`verbose` call (`nperm = 1`, `parallelComputing = FALSE`, `perm.plot = FALSE`) completes without error and prints `by_y method`; V2 asserts the `verbose = FALSE` path yields an `rbiomvr_perm` object with `perm.method = "by_y"`, the expected `p.value.summary` columns, one row per comparison, and bounded p-values.
3. `RBioFS/DESCRIPTION`: `Version: 0.8.4-20261213`.
4. `README.md` (repo root): changelog entry under the 0.8.4 roadmap section.
5. `git_RBioFS/docs/sessions/session-20261213_perm_method_verbose_fix.md` (new): implementation record.

### Deviation from the plan's test sketch (one item)

The plan sketched asserting on the function's *return value*. Testing showed `rbioReg_plsr_perm()` returns `NULL` when `perm.plot = FALSE` (trailing `if (perm.plot) {...}` with no `else`); the result object is assigned to `.GlobalEnv` as `<modelname>_perm` instead. The test retrieves `m_perm` from `.GlobalEnv` (cleaned up on exit). This pre-existing return behavior was left unchanged (out of scope; it also matches how `rbioClass_plsda_perm` consumers operate).

## Verification results

- **Reproduction** (reinstalled package, 0.8.4.20261213): default-`verbose` call completes and prints `Running permutation test using by_y method with 1 permutations...`; `verbose = FALSE` output identical to pre-fix (touched lines are all inside `if (verbose)` or a value-identical literal).
- **New tests**: 2 tests / 8 assertions, 0 failures.
- **Existing suites unchanged**: `test-rbioClass_plsda_zscore_minmax.R` 13 tests / 58 assertions (incl. P2b); `test-rbioClass_plsda_leakfree_cv.R` T1-T6, 6 tests / 12 assertions; all pass.
- **R CMD check** (exit 0): the `perm.method` NOTE is gone. Remaining `rbioReg_plsr_perm` NOTEs are the pre-existing `i` / `by_y_func` ones (explicitly out of scope). The 5 check WARNINGs (source-tree check directory, hidden files, unused Imports / missing `rbioReg_plsr_vip_plot` export, S3 consistency, Rd issues) are pre-existing and unrelated.
- **Diff scope**: RBioFS working tree limited to `R/rboReg_plsr.R`, the new test file, `DESCRIPTION`, `README.md`, and the new session note. Nothing committed (none requested).
- **nmt end-to-end canary RG1** (`train_reg.sh -i canary_reg_group.csv -s subjectid -y score -l -x`): exit 0; group-aware CV folds ON; final CV RMSE 1.1603 (sd 0.2791), at the honest-signal level (~1.0-1.2), nowhere near the ~0.25 row-level-leak collapse. Output artifacts in the OpenCode temp dir (`canary_rg1_20261213/`).

## Working-tree notes

- This repo: no source changes. Pre-existing working-tree state (not from this session): untracked assessment doc and a `docs/dev_prompts.md` prompt-log addition.
- RBioFS repo: changes left uncommitted in the working tree; package reinstalled locally.
- Reproduction/canary artifacts live in the OpenCode temp dir, not in any repo.