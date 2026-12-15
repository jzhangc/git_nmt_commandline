# Session summary: assessment of the "Phase B optional / minmax+CV designed error" comment (20261210 note) + fix plan

Date: 2026-12-14
Scope: assessment only in this session (no code changes). The comment under assessment is in
`docs/sessions/session-20261210-pls_zscore_minmax_migration_implementation.md` §5:
"Phase B (min-max inside the validation CV via a manual per-segment `mvrCv` replica) remains
optional/future; `minmax = TRUE` + CV/LOO is a designed error meanwhile."

## 1. Verdict

The comment is **still factually accurate**, and the limitation is **not a correctness or
leakage bug** in this repo — but it now has a **real use case** that the 20261210 plan said was
a precondition for attempting Phase B ("only if a real use case appears"). The use case: the
repo's **default** config (`minmax_norm=TRUE`) is silently ignored by the PLS-DA/PLSR
validation step. Recommendation: fix, in two phases (B = RBioFS package capability, safe and
additive; C = repo wiring, a user-visible behavior change that needs an explicit go-ahead).

## 2. Evidence (verified 2026-12-14 against the live trees)

### 2.1 The designed error still exists (Phase B not implemented)

- RBioFS source (`~/Documents/git_repo/git_RBioFS/RBioFS/R/`, working tree clean, HEAD
  `a19651c`, DESCRIPTION `Version: 0.8.4-20261214`):
  - `rbioClass_plsda.R:102-106` — `if (minmax_eff && validation != "none") stop(...)` naming the
    `pls::mvrCv` limitation.
  - `rboReg_plsr.R:96` — same guard.
  - Modeling path (`rbioClass_plsda.R:122-130`): `minmax = TRUE` is only wired for
    `validation = "none"` (`X <- zscore_minmax(x, zscore_eff, TRUE)$centerX`,
    `plsr(scale = FALSE, center = FALSE)`); CV/LOO is delegated wholesale to
    `pls::plsr(..., validation = "CV"/"LOO")` (i.e. `pls::mvrCv`), which can only fit
    per-segment center + z-score.
- Installed build: `packageVersion("RBioFS")` = `0.8.4.20261213`; its `rbioClass_plsda` /
  `rbioReg_plsr` formals include `zscore`/`minmax` (Phase A migration is present in the
  installed build), and the guard is in the installed code path.

### 2.2 Nothing in git_nmt_commandline can trigger the error

- The four PLS validation scripts never pass `zscore`/`minmax` to the package:
  `plsda_val_svm.R`, `cv_plsda_val_svm.R`, `reg_plsr_val_svm.R`, `cv_reg_plsr_val_svm.R`
  all call `rbioClass_plsda`/`rbioReg_plsr` with named args only (`ncomp`, `validation`,
  `segments`, `maxit`, `method`, `verbose`), so they run on defaults `zscore = TRUE,
  minmax = FALSE`.
- Non-CV scripts additionally hard-code a training-set-only z-score pre-step
  (`plsda_val_svm.R:111`, `reg_plsr_val_svm.R:111`: `x <- center_scale(x)$centerX` on
  `svm_m$inputX`, which in regular mode is the training subset only — leak-free but
  hard-coded z-score). The `cv_*` scripts pass raw features (the 2026-12-09 leak fix).
- Conclusion: within this repo the `stop()` can never fire. It is a fail-safe, not a defect.

### 2.3 The real remaining gap (the use case that unblocks Phase B)

- `minmax_norm=TRUE` is the **default** (`scripts/config_init.sh:63`; every
  `config_file_templates/config_template_*` ships `minmax_norm=TRUE`) and it controls the
  **SVM** pipeline transform via `_data_processing_config.RData` →
  `load_dat_process_config()` → `transform_train_test` / `group_aware_svm_cv` /
  `rbioClass_svm(zscore=, minmax=)`.
- The **PLS-DA/PLSR validation step never reads that config**: it neither calls
  `load_dat_process_config()` nor passes transform args (grep over the four scripts: zero
  hits). So in a default run, the SVM trains on min-max-normalized data while the PLS-DA/PLSR
  ncomp selection, permutation test, and ROC/AUC evaluation run on z-scored data. The
  config knob is silently ignored in the PLS step — the same class of
  knob-vs-pipeline inconsistency the 2026-11-26/28 and 2026-12-06/09 audits eliminated for
  the SVM and leakage paths.
- Default PLS validation is CV with 10 segments (`scripts/sys_init_class_2d.sh:161-162`:
  `plsda_validation="CV"`, `plsda_validation_segment=10`), so the z-score-only path is the
  one that always runs.

### 2.4 Assessment summary

| Question | Answer |
|---|---|
| Is the comment still true? | Yes — guard present in source and installed build; Phase B not implemented. |
| Is it a bug today? | No — nothing passes `minmax = TRUE` to the PLS functions; the error is a designed fail-safe; no leakage, no silent wrong numbers. |
| Does it still need fixing? | Yes, as an **optional enhancement**: it is the prerequisite for making the PLS-DA/PLSR step honor `minmax_norm`, which is currently silently ignored despite being the default. The 20261210 plan's "only if a real use case appears" gate is now met. |
| Urgency | Low. No correctness/leak impact; PLS step is eval-only (ncomp/permutation/AUC of the SVM results). |

## 3. Plan

### Phase B — RBioFS: min-max inside the validation CV (additive, safe)

Repo: `~/Documents/git_repo/git_RBioFS` (package source `RBioFS/`). Pure package work; no
consumer changes. The z-score-only path (the only path any current consumer uses) must stay
byte-identical, so the change cannot alter existing results.

1. New internal helper (e.g. `.rbio_pls_minmax_cv`) implementing a manual per-segment
   CV/LOO replica of `pls::mvrCv` for the min-max path: segment assignment, per-segment
   `zscore_minmax` fit on the segment's training rows only, application of the fitted params
   to the validation rows, `plsr(scale = FALSE, center = FALSE)` fit, prediction
   accumulation, and construction of an `object$validation` structure identical in shape to
   what `pls::plsr` produces (see prompt for the exact contract to replicate).
2. Replace the two `stop()` guards: `minmax_eff = TRUE` + `validation != "none"` routes to
   the helper instead of erroring. `validation = "none"` behavior unchanged.
3. Verify downstream consumers work on the replica output: `rbioClass_plsda_ncomp_select`,
   the q2/adjCV helpers (`validation$PRESS`, `validation$PRESS0`),
   `rbioClass_plsda_jackknife` (`validation$coefficients`),
   `rbioClass_plsda_perm`/`rbioReg_plsr_perm` (refit pass-through already forwards
   `zscore`/`minmax`; the `segments = length(object$validation$segments)` argument must get
   the right count from the replica), `rbioClass_plsda_roc_auc` (stored whole-dataset
   params path is untouched).
4. Tests: extend `test-rbioClass_plsda_zscore_minmax.R` (P4 flips from `expect_error` to a
   working fit; manual-PRESS equality; leakage gate; downstream-consumer smoke tests) and
   extend the T1-T6 leak-free gate file with a min-max variant. Re-run the full suite plus
   the 2026-12-10 P1 byte-identity gate for the z-score path (fixed seed, delta 0).
5. Docs/packaging: roxygen limitation text becomes "supported"; `man/` regenerated;
   DESCRIPTION version bump; README changelog; RBioFS AGENTS.md note.

### Phase C — git_nmt_commandline: wire the config into the PLS step (behavior change)

Repo: this repo. **User-visible behavior change**: with the default `minmax_norm=TRUE`, PLS-DA/
PLSR validation metrics (PRESS/Q2, ncomp selection, permutation p-values, AUC inputs) will
change for every future run. Requires explicit go-ahead, a version bump, and intentional
canary baseline updates.

1. In `plsda_val_svm.R`, `cv_plsda_val_svm.R`, `reg_plsr_val_svm.R`,
   `cv_reg_plsr_val_svm.R`: `source("R_files/dat_transform.R")`, call
   `load_dat_process_config()`, and pass `zscore = tr$zscore`, `minmax = tr$minmax` to every
   `rbioClass_plsda`/`rbioReg_plsr` call (including the ncomp=1 error-fallback refits).
2. Remove the `center_scale(x)$centerX` pre-step from `plsda_val_svm.R:111` and
   `reg_plsr_val_svm.R:111` (pass raw `svm_m$inputX`): min-max bounds must be fit by the
   package on the correct row subset (training-only in regular mode, per-segment in the
   validation CV), and a pre-z-scored input would defeat `minmax = TRUE`.
3. Config-semantics decision (must be resolved before implementing, see §4): how
   `minmax_norm=TRUE` + `zscore_standardization=TRUE` maps onto the package flags, given the
   existing shell warning calls that combination "equivalent to zscore_standardization=TRUE
   only" while `fit_dat_transform` actually applies min-max then centering, and
   `zscore_minmax` applies z-score then min-max.
4. Verification: canary G1/RG1 (+ RG2/RG3) re-run; stored `plsda_m_optim`/`plsr_m_optim`
   validation PRESS will legitimately differ from the pre-change baseline → record the new
   values as the post-Phase-C baseline instead of asserting equality; add a
   `verify_transform_fit.R`-style check that the stored `centerX` of the PLS model equals the
   expected subset fit. Version bump + README + AGENTS.md updates.

## 4. Decision points (resolve before Phase C)

1. **Phase C go/no-go.** Phase B alone changes nothing for repo users (the scripts still
   pass no transform args). Phase C is where results change. Do it only with explicit
   approval, since it alters evaluation metrics of every default run.
2. **Both-flags semantics.** `minmax_norm=TRUE` + `zscore_standardization=TRUE` currently:
   shell warns "equivalent to zscore only" (`scripts/config_init.sh:350-351`); SVM path
   applies min-max then mean-centering (`fit_dat_transform`); package `zscore_minmax`
   applies z-score then min-max. Phase C wiring must pick one mapping and state it; the
   cleanest option is to pass both flags through unchanged (`zscore = tr$zscore`,
   `minmax = tr$minmax`) and drop the now-misleading "equivalent to zscore only" warning,
   or align the warning text with the actual composed behavior.
3. **LOO scope.** Decide whether the Phase B replica must support `validation = "LOO"`
   (jackknife `PRESS0`/`coefficients`) in the first iteration, or ship CV-only and keep the
   `stop()` for LOO. The repo only ever uses `plsda_validation="CV"` (10 segments), so
   CV-only-first is defensible; the 20261210 plan text covered both.

## 5. Implementation prompt — Phase B (RBioFS package)

```text
Implement Phase B of the PLS-DA/PLSR zscore_minmax migration in the RBioFS package
(~/Documents/git_repo/git_RBioFS, nightly branch, package source RBioFS/). Design and
rationale: git_nmt_commandline/docs/sessions/
session-20261214-pls_minmax_cv_comment_assessment_and_phase_b_plan.md (§3 Phase B) and
session-20261210-pls_zscore_minmax_plan_and_zcore_typo_rename.md (Phase B paragraph).
Context: Phase A (2026-12-10/14, RBioFS 0.8.4-20261214) added zscore/minmax formals to
rbioClass_plsda() and rbioReg_plsr(); minmax = TRUE currently works only with
validation = "none" and is rejected with stop() for CV/LOO because pls::mvrCv can only fit
per-segment center + z-score. Your task: make minmax = TRUE work inside the validation CV
via a manual per-segment replica of mvrCv, WITHOUT changing the z-score-only path in any
way (it must remain byte-identical).

Pre-implementation audit (do this first, report findings):
1. Inspect pls::mvrCv and pls::plsr validation internals (pls:::mvrCv, pls:::cvsegments) and
   an actual fit: str(pls::plsr(..., validation = "CV", segments = 5, jackknife = TRUE)$validation)
   and the same for "LOO". Record the exact structure downstream RBioFS code reads:
   validation$segments (what is stored, its length semantics — note
   rbioClass_plsda_perm passes segments = length(object$validation$segments)),
   validation$PRESS, validation$PRESS0, validation$pred (dims), validation$coefficients
   (jackknife; used by rbioClass_plsda_jackknife / rbioClass_plsda_q2), and anything
   rbioClass_plsda_ncomp_select / rbioReg_plsr_ncomp_select reads.
2. Locate the current guard and modeling branches: rbioClass_plsda.R ~lines 100-175
   (guard at ~102; minmax branch builds X via zscore_minmax and calls plsr with
   scale = FALSE, center = FALSE; the non-minmax branch centers via center_scale(x,
   scale = FALSE)$centerX and delegates validation to pls::plsr), and rboReg_plsr.R
   (guard at ~96, same pattern). Confirm the perm refit closures already forward
   zscore/minmax from object$centerX (they do since Phase A).

Implementation:
1. Add an internal helper .rbio_pls_minmax_cv(x, Y, ncomp, zscore_eff, validation,
   segments, segment.type, method, maxit, ...) (name of your choosing) that:
   - assigns segments once (replicating pls:::cvsegments semantics: contiguous or
     randomly-assigned folds per segment.type; leave-one-out for "LOO"), and reuses the same
     assignment for PRESS accumulation and the stored validation$segments;
   - per segment: fits zscore_minmax(x[train_rows, ], zscore = zscore_eff, minmax = TRUE,
     verbose = FALSE), applies the FITTED params to the validation rows with
     .apply_zscore_minmax (or the existing .subset/.apply machinery — do not re-fit);
   - fits plsr(Y_train ~ X_train, scale = FALSE, center = FALSE, ncomp = <scalar ncomp>,
     method = method, maxit = maxit) on the transformed training rows;
   - predicts the validation rows. GOTCHA (documented in the 2026-12-10 session notes):
     pls:::predict.mvr returns the ncomp-component prediction in slice 1 for a SCALAR ncomp
     but per-component slices for a 1:ncomp vector — pass scalar ncomp and index carefully;
   - accumulates squared prediction errors into PRESS per component per segment; builds
     PRESS0 the same way pls does for jackknife = TRUE (verify against the audit in step 1;
     for LOO the held-out prediction for row i is the model fit without row i);
   - returns a list with EXACTLY the fields and shapes recorded in the audit, so every
     downstream consumer (ncomp_select, q2/adjCV, jackknife, perm, roc inputs) works
     unmodified. Include the segment IDs/vector in validation$segments with the same
     length semantics as pls::plsr produces.
2. In rbioClass_plsda() and rbioReg_plsr(): remove the minmax + CV/LOO stop() guards; route
   minmax_eff = TRUE with validation != "none" to the helper after the full-model fit (the
   full-model fit path — whole-dataset zscore_minmax + plsr(scale = FALSE, center = FALSE)
   — is already implemented and stays as is; the helper only produces the $validation
   section). Keep validation = "none" behavior byte-identical. Keep the z-score-only path
   (minmax = FALSE) completely untouched: it must still delegate to pls::plsr exactly as
   today. If decision point 3 in the session note says LOO is deferred, keep stop() for LOO
   only and say so in the error message.
3. Verify rbioClass_plsda_perm / rbioReg_plsr_perm: the refits now call
   rbioClass_plsda(zscore = ..., minmax = TRUE, validation = <CV>, segments = ...) and must
   run the min-max CV protocol on raw inputX (they already refit on raw inputX; confirm the
   segments count argument resolves correctly against the replica's validation$segments).
4. Roxygen: update @param minmax and the @details limitation text in BOTH functions (min-max
   now supported with CV; state the per-segment protocol). Regenerate man/ with
   roxygen2::roxygenise(roclets = "rd").
5. DESCRIPTION: version bump per repo convention. README.md changelog entry. Update the
   RBioFS AGENTS.md bullets if they mention the limitation.

Tests (RBioFS/tests/testthat/):
1. test-rbioClass_plsda_zscore_minmax.R: flip P4 from expect_error to a working fit for both
   rbioClass_plsda and rbioReg_plsr (minmax = TRUE + validation = "CV", fixed seed).
2. New gate: manual PRESS equality — an independent hand-rolled per-segment reference
   (fit zscore_minmax on train rows, apply, plsr, predict, accumulate) must match
   object$validation$PRESS within 1e-10 for several (ncomp, segments) combos; same for LOO
   if implemented (PRESS0/Q2 computable via rbioClass_plsda_q2).
3. New leakage gate (extend test-rbioClass_plsda_leakfree_cv.R, T1-T6 style): for each
   segment, the transform used on validation rows equals the training-rows-only
   zscore_minmax fit (colMin/colMax/meanX/columnSD of the train rows), NOT a
   whole-dataset fit; construct data where a whole-dataset-fit leak would change predictions
   measurably (extreme-value row placed in a held-out segment).
4. Byte-identity gate (replicate the 2026-12-10 P1 gate): with a fixed seed, all
   minmax = FALSE fits (CV/LOO/none, classification + regression, zscore TRUE/FALSE) must be
   bit-identical to the pre-change build (save reference RDS from the current installed
   build BEFORE editing; compare coefficients, validation$PRESS, Ymeans, centerX fields;
   tolerance 0 for coefficients/PRESS, 1e-10 for transform params).
5. Downstream smoke tests on a minmax + CV model: ncomp_select runs, q2/adjCV runs,
   rbioClass_plsda_perm runs (small nperm) and its refits execute the min-max CV protocol,
   roc_auc runs.
6. Full suite: R CMD INSTALL then test_dir; FAIL 0 / ERR 0; the pre-existing 14 WARN baseline
   must not grow; PASS count grows only by the new expectations.

Constraints:
- Do NOT modify the minmax = FALSE code paths, pls delegation, or stored centerX contract
  (zscore_minmax result + legacy scale field) — consumers depend on them.
- Do NOT touch rbioFS / legacy.R center_scale callers (out of scope).
- No commits (policy: commit only on request). Report a verification table like the
  2026-12-10 session note, including the byte-identity deltas.
```

## 6. Implementation prompt — Phase C (git_nmt_commandline wiring; only after §4.1 approval)

```text
Wire the data-processing transform config into the PLS-DA/PLSR validation step of
git_nmt_commandline, so minmax_norm / zscore_standardization are honored there instead of
being silently ignored. Prerequisite: Phase B of the RBioFS migration implemented and
installed (minmax = TRUE works with validation = "CV"; check
packageVersion("RBioFS") and that rbioClass_plsda(minmax = TRUE, validation = "CV") no
longer stops).

Context: the SVM path already honors the config via _data_processing_config.RData ->
load_dat_process_config() (R_files/dat_transform.R) -> transform_train_test /
group_aware_svm_cv / rbioClass_svm(zscore=, minmax=). The four PLS validation scripts pass
no transform args, and two of them hard-code a training-set-only z-score
(center_scale(x)$centerX). Defaults: minmax_norm=TRUE, zscore_standardization=FALSE,
plsda_validation="CV", 10 segments.

Changes:
1. R_files/plsda_val_svm.R and R_files/cv_plsda_val_svm.R:
   - source("R_files/dat_transform.R") near the other helpers;
   - tr <- load_dat_process_config();
   - REMOVE the line `x <- center_scale(x)$centerX` from plsda_val_svm.R (keep
     x <- svm_m$inputX raw); in cv_plsda_val_svm.R x is already raw — just add the config
     load;
   - pass zscore = tr$zscore, minmax = tr$minmax to EVERY rbioClass_plsda call, including
     both error-fallback ncomp = 1 refits in each tryCatch.
2. R_files/reg_plsr_val_svm.R and R_files/cv_reg_plsr_val_svm.R: same pattern with
   rbioReg_plsr (remove center_scale pre-step from reg_plsr_val_svm.R).
3. Resolve §4.2 (both-flags semantics) first: if the decision is to drop the
   "equivalent to zscore_standardization=TRUE only" warning in scripts/config_init.sh, do so
   in the same change and state the composed behavior in the warning-free path; otherwise
   keep the warning and pass both flags through unchanged anyway, documenting the mapping.
4. Update docs: AGENTS.md "Data transformation" section — the PLS-DA/PLSR validation step now
   receives the config flags and passes raw features with zscore/minmax to RBioFS >= <phase-B
   version>; README.md version-bump entry (repo convention: 0.5.x-YYYYMMDD, substantive
   changes only).

Verification (all from repo root):
1. Canary suite: bash data/leakage_canary/run_canaries.sh (G1, G2, T1, T2, U1) and
   run_canaries_conn.sh / run_canaries_conn_reg.sh (RG1R-RG3R) as feasible; the PLS-DA/PLSR
   artifacts must be produced without errors.
2. Transform-fit check (extend data/leakage_canary/verify_transform_fit.R or add a sibling):
   load plsda_m_optim / plsr_m_optim from a canary run with minmax_norm=TRUE and assert
   object$centerX equals the expected fit (whole training subset in regular mode; whole
   dataset in CV-only mode) with minmax = TRUE, and equals the z-score-only fit when
   minmax_norm=FALSE — i.e. the config actually reaches the PLS step.
3. PRESS baseline: stored validation PRESS values WILL legitimately change vs the pre-change
   baseline (that is the point of the change). Record post-change values as the new baseline
   in the session note; do NOT assert equality against old baselines.
4. Spot-check that a zscore_standardization=TRUE, minmax_norm=FALSE run reproduces the
   pre-change PLS artifacts (delta 0) — this proves the wiring is a no-op for
   z-score-only configs.
5. No commits (policy: commit only on request).
```

## 7. Follow-ups recorded

- The 20261210 note's other follow-ups (no commits in either repo, `rbioFS`/`legacy.R`
  `center_scale` migration, full canary re-run) are untouched by this assessment.
- If Phase C is approved and implemented, append the outcome to this note (or a new
  `session-YYYYMMDD-...` note per convention) including the new PRESS baseline values.