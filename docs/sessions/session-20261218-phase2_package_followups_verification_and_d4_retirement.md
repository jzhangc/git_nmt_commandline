# Session 2026-12-18 — Phase 2 package follow-ups: verified, closed; D4 warnings re-gated

## Metadata

- **Date:** 2026-12-18
- **Repo / branch:** `git_nmt_commandline`, `nightly`; changes left **uncommitted** in the working tree (no commit requested this session)
- **Trigger:** the four "Package follow-ups (RBioFS / e1071mc)" items recorded in `docs/sessions/session-20261217-phase2_execution_summary.md`
- **Upstream specs:**
  - RBioFS: `git_RBioFS/docs/sessions/session-20261218-perm_group_aware_shap_seed_implementation.md` (group-aware perm + SHAP seed, 0.8.4-20261218)
  - e1071mc: `e1071mc/docs/sessions/session-20261218-empty-cv-fold-fix_execution.md` (empty CV folds, 1.7-20-20261218)
- **Outcome: all four follow-up items RESOLVED.** Both packages installed and functionally verified; the NMT-side downstream work (D4 warning re-gate per RBioFS plan §7) implemented and verified with a perm-enabled repeated-sampleid canary.

## Item-by-item verification

### 1. `rbioClass_svm_perm` group-aware null — RESOLVED (RBioFS 0.8.4.20261218)

- `packageVersion("RBioFS")` = `0.8.4.20261218`; `names(formals(rbioClass_svm_perm))` contains `sampleIds`.
- Package source resolves ids from `object$sampleIds` when no explicit vector is passed, so **no NMT call-site change was needed** (RBioFS plan §7.2): the four perm call sites keep passing only `object`.
- Group path engaged in the verification run (see canary evidence below): 32 unique training subjects ≥ `svm_cross_k = 5`, no `unique-IDs < svm.cross.k` fallback warning, no boot warning (`tune.method = "cross"`).

### 2. `rbioClass_svm` persists `sampleIds` — RESOLVED (already true; confirmed on the installed build)

- `deparse(rbioClass_svm)` shows `m$sampleIds <- sampleIds`; the loaded GC1 model RData carries `svm_m$sampleIds` (128 ids, 32 unique) and `svm_m$n_cores = 2` (D8 force intact).
- NMT has passed `sampleIds =` into all four final-model fits since Phase 2 batch 2a (`e0b8a96`); unchanged.

### 3. e1071mc empty CV test folds — RESOLVED (e1071mc 1.7.20.20261218)

- The fix was committed in the e1071mc repo (`03023de`, on `nightly`) but **the installed package was still 1.7.19** at session start — the fix was inert until now. Reinstalled from the repo tree.
- Install used a throwaway `R_USER` Makevars pointing `CC`/`CXX` at `/usr/bin/clang{,++}` (the e1071mc session's environment note: R's Makeconf pins Homebrew clang 23.1.7, which cannot compile `svm.cpp` against the current macOS SDK). No repo files changed for this.
- Post-install: `packageVersion("e1071mc")` = `1.7.20.20261218`; `Rscript tests/svm_mc_cv.R` (17 checks against the **installed** build) → ALL PASS.

### 4. SHAP `randomState` semantics — RESOLVED (RBioFS 0.8.4.20261218)

- Package side fixed (0 legal, NA tolerated, garbage/length>1/`Inf` stop). NMT call sites verified unchanged as planned: all four (`ml_svm.R:602`, `ml_svm_nofs.R:429`, `cv_ml_svm.R:558`, `cv_ml_svm_nofs.R:365`) pass `randomState = CONFIG_LIST$RANDOM_STATE` with the existing tryCatch retained (it covers unrelated failures; RBioFS plan §7.3).
- Repo-side seed handling (`random_state=0` legal) already landed in NMT Phase 2 batch 2g (`8df40c4`).

## Changes in this repo

### D4 warning re-gate (the only code change)

The four classification ML scripts (`R_files/ml_svm.R`, `R_files/ml_svm_nofs.R`, `R_files/cv_ml_svm.R`, `R_files/cv_ml_svm_nofs.R`) each carried an unconditional `if (has_repeated_sampleid)` block writing two results-file warnings (B-N5: perm refits row-level / p-value not group-aware; D3: bootstrap tuning cannot group). With RBioFS ≥ 0.8.4.20261218 the first warning is **false** and the second is owned by the package (perm emits its own boot warning).

Decision: **re-gate, not delete** (RBioFS plan §7.1 allows either). The block now fires only when

```r
if (has_repeated_sampleid && utils::packageVersion("RBioFS") < "0.8.4.20261218") {
```

Rationale: `r_dependency_check.R` only installs RBioFS when it is *missing* (never upgrades), so legacy installs remain possible; for them both warnings are still accurate. Gate constant: the plan pinned `0.8.4.20261217`, but the first **shipped** build carrying the fix is `0.8.4.20261218` (RBioFS session deviation 4); using the shipped version is unambiguous and behaves identically. Verified `packageVersion(...) < "0.8.4.20261218"` evaluates to `FALSE` on the installed build (string comparison against `package_version` works; `utils::package_version` is not exported and was not used).

Regression files untouched: no D4 block exists there (regression `by_y` perm is row-level by design and carries no such warning), and `z_legacy/` copies untouched per repo convention.

### Bookkeeping

- `docs/sessions/session-20261217-phase2_execution_summary.md`: the Package follow-ups section carries a dated status annotation; each item marked RESOLVED with its package version and spec pointer (original text preserved).
- `README.md`: ICEBOX entry added (SVM module updates) describing the dependency closure and the expected p-value behavior change. No version bump (not requested; ICEBOX is the documented home for unreleased changes).

## Verification

1. **Parse gate:** all four touched R files parse (`Rscript -e 'parse(...)'`).
2. **e1071mc:** installed build 1.7.20.20261218; `tests/svm_mc_cv.R` 17/17 ALL PASS (includes the empty-fold crash scenario red→green and bit-identity of unaffected paths).
3. **Perm-enabled repeated-sampleid canary** (RBioFS plan §7.4), `train_class.sh` regular mode on `canary_group.csv` with `config_gc1` (`svm_perm_n=19`, `svm_perm_method="by_y"`, repeated subjectids), output dir under the session temp folder:
   - exit 0.
   - **Zero** D4 warning lines in both the results txt and stdout (grep count 0/0) — the re-gate holds on the current package.
   - Internal-CV accuracy 0.75 (GC1 honest group-level expectation; matches the Phase 2 post-fix value).
   - Permutation test completed: 19 permutations, p-value 0.1.
   - Nested-CV AUC 0.7067 / final-CV AUC 0.725 (honest signal levels, ~0.6-0.75 band).
   - Group-aware path engagement: model RData shows `svm_m$sampleIds` (128 ids / 32 unique) and `n_cores = 2`; no RBioFS fallback warnings in stdout or LOG (only the pre-existing unrelated PLS-DA ncomp warning).

## Caveats / not verified

- **Old-vs-new p-value comparison not performed.** RBioFS plan §7.4 expected the p-value to change (the null is now group-aware). The pre-fix p-value for this canary was never recorded in the Phase 2 session docs, and the old RBioFS build (0.8.4-20261214) is not installed, so the comparison could not be run cheaply. The semantic change itself is covered by the RBioFS T1-T8 test suite (411 PASS). The observed p = 0.1 is the first recorded group-aware value for this canary; record it as the new baseline.
- SHAP `randomState` NA/0 tolerance verified only at the RBioFS package-test level (not re-run here through the full NMT SHAP path; the call sites are unchanged and the tryCatch still contains anything unexpected).
- e1071mc repo state: fix committed on its `nightly`, but its own session left the working tree/commit split pending user approval — outside this repo's scope.

## Files touched (uncommitted)

- `R_files/ml_svm.R`, `R_files/ml_svm_nofs.R`, `R_files/cv_ml_svm.R`, `R_files/cv_ml_svm_nofs.R` (D4 re-gate)
- `README.md` (ICEBOX entry)
- `docs/sessions/session-20261217-phase2_execution_summary.md` (status annotation)
- `docs/sessions/session-20261218-phase2_package_followups_verification_and_d4_retirement.md` (this document)

Pre-existing uncommitted edit in `docs/dev_prompts.md` (user's): left untouched.