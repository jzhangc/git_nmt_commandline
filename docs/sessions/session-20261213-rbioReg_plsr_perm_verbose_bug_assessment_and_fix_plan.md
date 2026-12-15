# Assessment of the `rbioReg_plsr_perm` verbose-branch `perm.method` bug: still open, fix planned

Date: 2026-12-13
Scope (planned, not yet applied): RBioFS package repo
`~/Documents/git_repo/git_RBioFS/RBioFS/R/rboReg_plsr.R` (+ tests, DESCRIPTION, README changelog).
No changes needed in this repo (`git_nmt_commandline`).
Origin: assesses the follow-up bullet from
`docs/sessions/session-20261209-cv_only_plsda_val_leak_fix_implementation.md` (Not done /
follow-ups): "rbioReg_plsr_perm verbose-branch perm.method bug remains (pre-existing,
unreachable with verbose = FALSE)." The 2026-12-09 plan
(`session-20261209-cv_only_plsda_val_leak_fix_plan.md`, Notes) had left it out of scope:
"Fix separately if/when the regression perm gets a verbose caller."

## Assessment: still needs fixing (confirmed 2026-12-13, working tree + installed package)

Evidence gathered against the current tree and the installed build:

1. **The bug is live.** In
   `git_RBioFS/RBioFS/R/rboReg_plsr.R`, `rbioReg_plsr_perm()` (signature L419-423) has **no**
   `perm.method` argument, but the verbose progress message at L478 references it:
   `if (verbose) cat(paste0("Running permutation test using ", perm.method, " method ", ...))`.
   With no binding anywhere in the function environment, the message evaluates to a hard error:
   `object 'perm.method' not found`.

2. **The follow-up note's "unreachable" qualifier is misleading.** The wording in the
   2026-12-09 session doc is true only for this repo's callers, both of which explicitly pass
   `verbose = FALSE` (`R_files/reg_plsr_val_svm.R:174-180`,
   `R_files/cv_reg_plsr_val_svm.R:178-184`). But `verbose` defaults to `TRUE` in the function
   signature, so **any external/default call to the exported function errors out before running
   a single permutation**. Reproduced 2026-12-13 against the installed 0.8.4-20261210 (same
   source):

   ```
   === verbose = TRUE (package default) ===
   Parallel computing: OFF
   Error in RBioFS::rbioReg_plsr_perm(object = m, nperm = 1, parallelComputing = FALSE, ...):
     object 'perm.method' not found

   === verbose = FALSE ===
   OK (no error)
   ```

   So this is not a dormant cosmetic issue; it breaks the documented default usage of an
   exported, user-facing function. (Copy-paste origin: the classification counterpart
   `rbioClass_plsda_perm()` *has* a `perm.method` argument with `match.arg` at
   `R/rbioClass_plsda.R:767-779`, and its identical message at L863 works.)

3. **R CMD check already flags it.** `git_RBioFS/RBioFS/RBioFS.Rcheck/00check.log:370`:
   `rbioReg_plsr_perm: no visible binding for global variable 'perm.method'`. A correct fix
   clears this check NOTE.

4. **`by_y` is the only method this function can support.** The function implements exactly one
   permutation closure, `by_y_func` (L451-475), and already hardcodes the method in its output
   object: `out <- list(perm.method = "by_y", ...)` (L525). The design intent is confirmed by
   `rbioClass_svm_perm()` (`R/rbioClass_svm_assessment.R:1506`), which explicitly rejects
   `perm.method = "by_feature_per_y"` for regression models. The regression perm simply never
   got the method name localized into the function body.

5. **No nmt-repo code change is implied.** Both nmt callers pass `verbose = FALSE` and are
   unaffected by the fix; `z_legacy/` copies are frozen. The fix lives entirely in RBioFS.

Conclusion: the residual is still valid, and its severity is higher than recorded (default
`verbose = TRUE` = hard error for external users, not merely a wrong-string risk). The fix is
tiny and low-risk; recommend doing it.

## Fix plan

Single-concern change in RBioFS: give the function a local `perm.method <- "by_y"` binding and
use it in both places that need the method name, so the verbose message works and the R CMD
check NOTE disappears.

1. `R/rboReg_plsr.R`, in `rbioReg_plsr_perm()`: add `perm.method <- "by_y"  # regression perm
   only implements label permutation (cf. rbioClass_svm_perm rejecting by_feature_per_y for
   regression)` near the top of the body (with the argument checks, around L424-434).
2. L478: unchanged text; the message now resolves against the local binding.
3. L525: replace the literal `perm.method = "by_y"` in the `out` list with the shorthand
   `perm.method = perm.method` (or keep the literal — the local binding is what fixes the
   message; using the variable in both spots keeps one source of truth).
4. **Rejected alternative:** adding a `perm.method = c("by_y", ...)` argument for symmetry with
   `rbioClass_plsda_perm()`. Rejected because `by_feature_per_y` is not implemented (and by
   design not allowed) for regression, so the argument would advertise a nonexistent feature
   and change the public signature. Local binding only.
5. Tests (RBioFS `tests/testthat/`): add a small test file (e.g.
   `test-rbioReg_plsr_perm_verbose.R`), modeled on `test-rbioClass_plsda_zscore_minmax.R`
   (`mk_plsr_data()` at L34-40, P2b at L130-142):
   - Build a small `rbiomvr` regression model (`rbioReg_plsr(..., validation = "CV")`).
   - `expect_message`/`capture.output` that a `verbose = TRUE` call (`nperm = 1`,
     `parallelComputing = FALSE`, `perm.plot = FALSE`, `setwd(tempdir())`) completes without
     error and prints `by_y method`.
   - Gate that the `verbose = FALSE` path is byte-unchanged (same p-value summary; the fix
     cannot alter it because every touched line is inside an `if (verbose)` branch or a
     value-identical literal).
6. Version/changelog per RBioFS convention (see
   `git_RBioFS/docs/sessions/session-20261210_readme_backport_and_version_convention.md`):
   nightly stays on 0.8.4, bump `RBioFS/DESCRIPTION` to `0.8.4-20261213`; add a README
   changelog entry under the 0.8.4 roadmap section ("A bug fixed for rbioReg_plsr_perm():
   verbose messages (default) failed with 'object perm.method not found'").
7. Reinstall the package and re-run the reproduction script to confirm the default call now
   completes.

Verification plan:

- New testthat file passes; full RBioFS test suite passes (in particular
  `test-rbioClass_plsda_zscore_minmax.R` P2b and the leakfree T1-T6 suite must be unchanged).
- Reproduction script above: `verbose = TRUE` call no longer errors; its message contains
  `by_y method`; `verbose = FALSE` output identical to before.
- `R CMD check` no longer reports `no visible binding for global variable 'perm.method'`
  (the pre-existing NOTEs for `i` / `by_y_func` are unrelated and out of scope).
- `git diff` in RBioFS limited to `R/rboReg_plsr.R`, the new test file, `DESCRIPTION`,
  `README.md`.
- nmt repo: no diff expected; optionally re-run one regression canary
  (`data/leakage_canary/run_canaries*.sh`) to confirm end-to-end behavior is untouched.

## Implementation prompt (detailed instructions)

> **Task: fix the `rbioReg_plsr_perm()` verbose-branch `perm.method` bug in the RBioFS package
> (`~/Documents/git_repo/git_RBioFS`), per the plan in
> `git_nmt_commandline/docs/sessions/session-20261213-rbioReg_plsr_perm_verbose_bug_assessment_and_fix_plan.md`.**
>
> Context: `rbioReg_plsr_perm()` in `RBioFS/R/rboReg_plsr.R` (signature at ~L419-423) has no
> `perm.method` argument, but its verbose progress message (~L478) references `perm.method`,
> and `verbose` defaults to `TRUE`. Any default call therefore errors with `object 'perm.method'
> not found` before running any permutation. The function implements only label permutation
> (`by_y_func`) and already hardcodes `perm.method = "by_y"` in its output list (~L525). Do NOT
> add a `perm.method` argument (by_feature_per_y is unimplemented and rejected for regression by
> `rbioClass_svm_perm()`); bind it locally instead.
>
> Changes (in the RBioFS repo only):
>
> 1. In `RBioFS/R/rboReg_plsr.R`, inside `rbioReg_plsr_perm()`, add near the top of the body
>    (with the argument checks, after the `model.type` check at ~L434):
>    `perm.method <- "by_y"  # regression perm implements label permutation only`
>    Leave the L478 message line itself unchanged.
> 2. In the `out <- list(...)` (~L525), change `perm.method = "by_y"` to `perm.method =
>    perm.method` so the local binding is the single source of truth. Value identical.
> 3. Add `RBioFS/tests/testthat/test-rbioReg_plsr_perm_verbose.R` with a regression model built
>    like `mk_plsr_data()` in `test-rbioClass_plsda_zscore_minmax.R` (set.seed(42), n = 60,
>    p = 4) fit with `rbioReg_plsr(..., validation = "CV", segments = 5, verbose = FALSE)`;
>    then assert (a) a `verbose = TRUE` call (`nperm = 1`, `parallelComputing = FALSE`,
>    `perm.plot = FALSE`, `setwd(tempdir())` with `on.exit` restore) produces no error and its
>    captured output matches `by_y method`; (b) a `verbose = FALSE` call returns a
>    `rbiomvr_perm` object whose `p.value.summary` has the same shape/columns and whose
>    `perm.method` field is `"by_y"`.
> 4. Bump `RBioFS/DESCRIPTION` `Version:` to `0.8.4-20261213` (nightly convention: no minor
>    bump; see `git_RBioFS/docs/sessions/session-20261210_readme_backport_and_version_convention.md`).
> 5. Add a `README.md` changelog entry under the 0.8.4 roadmap section, in the existing style
>    (cf. "A bug fixed for rbioReg_plsr_perm() where the intercept term wasn't excluded"):
>    verbose messaging of `rbioReg_plsr_perm()` no longer fails with
>    "object 'perm.method' not found".
> 6. Write a session note `git_RBioFS/docs/sessions/session-20261213_perm_method_verbose_fix.md`
>    recording the change and verification results.
>
> Constraints:
>
> - Do NOT change the `rbioReg_plsr_perm()` signature, the `by_y_func` closure, any other
>   function in `rboReg_plsr.R`, or the classification counterparts
>   (`rbioClass_plsda_perm()` already works; `rbioClass_svm_perm()` already works).
> - Do NOT touch anything in `git_nmt_commandline` (its callers pass `verbose = FALSE` and are
>   unaffected) or `z_legacy/`.
> - Do NOT fix the unrelated R CMD check NOTEs about `i` / `by_y_func` in the same change.
> - Do not commit unless explicitly asked.
>
> Verification (run and report results):
>
> 1. Reinstall RBioFS from source; run the 2026-12-13 reproduction: a default-`verbose`
>    `rbioReg_plsr_perm(object = m, nperm = 1, parallelComputing = FALSE, perm.plot = FALSE)`
>    call must complete without error and print `Running permutation test using by_y method`.
> 2. Run the new test file plus the existing suites
>    `test-rbioClass_plsda_zscore_minmax.R` (esp. P2b) and
>    `test-rbioClass_plsda_leakfree_cv.R` (T1-T6): all must pass unchanged.
> 3. `R CMD check` log: the `no visible binding for global variable 'perm.method'` NOTE must be
>    gone.
> 4. `git diff` must show only `R/rboReg_plsr.R`, the new test file, `DESCRIPTION`, `README.md`
>    (plus the new session note).

## Working-tree notes

- Assessment only; no code was modified in either repo during this session.
- The 2026-12-09 wording "unreachable with `verbose = FALSE`" understated the issue: the
  package default is `verbose = TRUE`, so the bug fires for any external/default caller. This
  assessment supersedes that qualifier.
- Reproduction artifacts live in the OpenCode temp dir (`repro_permmethod.R`), not in any repo.