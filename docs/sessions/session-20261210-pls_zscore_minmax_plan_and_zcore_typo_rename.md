# Session summary: `zcore_minmax` -> `zscore_minmax` rename (done) + PLS-DA/PLSR `zscore_minmax` migration (plan)

Date: 2026-12-10
Repos: `~/Documents/git_repo/git_RBioFS` (nightly branch, working tree), `~/Documents/git_repo/git_nmt_commandline`.
Predecessor: `docs/sessions/session-20261209-cv_only_plsda_val_leak_fix_implementation.md` (RBioFS 0.8.5-20261209 leak fix, uncommitted in both repos at the time of writing).

## Part 1 — `zcore_minmax` is a typo; renamed to `zscore_minmax` (implemented and verified this session)

### Evidence that it is a typo

| Source | Finding |
|---|---|
| `git_RBioFS/prompts.md:62` | The original 2026-10-18 task prompt itself said `named "zcore_minmax()"` — the typo entered at creation. |
| `git_RBioFS/README.md:114,118` | The user-facing changelog already documented the function as `zscore_minmax()` (the intended name). |
| `git_RBioFS/docs/session_20261124_indent_typo_assessment.md:53`, `session_20261125_indent_typo_assessment_round2.md:115` | A past audit flagged the README's `zscore_minmax()` as "name drift" and deferred it, wrongly assuming the code name was canonical. |
| Semantics | The parameter is `zscore`; the transform is z-score standardization. "zcore" is not a term. |

### What was changed (git_RBioFS working tree)

Global rename `zcore_minmax` -> `zscore_minmax` (which also renames `.apply_zcore_minmax` ->
`.apply_zscore_minmax`, `.subset_zcore_minmax` -> `.subset_zscore_minmax`,
`print.zcore_minmax` -> `print.zscore_minmax`, and the S3 class string):

- `RBioFS/R/rbioUtil.R` (function, print method, both internal helpers, roxygen text)
- `RBioFS/R/rbioClass_svm.R`, `RBioFS/R/rbioClass_svm_assessment.R` (call sites + roxygen link)
- `RBioFS/NAMESPACE` (`export(zscore_minmax)`, `S3method(print,zscore_minmax)`)
- `RBioFS/man/`: deleted `zcore_minmax.Rd`, `dot-apply_zcore_minmax.Rd`, `dot-subset_zcore_minmax.Rd`;
  regenerated with `roxygen2::roxygenise(roclets = "rd")` -> new `zscore_minmax.Rd`,
  `dot-apply_zscore_minmax.Rd`, `dot-subset_zscore_minmax.Rd`, updated `rbioClass_svm.Rd`
- `RBioFS/tests/testthat/`: `test-zcore_minmax.R` renamed to `test-zscore_minmax.R`; references updated in
  `test-rbioClass_svm_cv_transform.R`, `test-rbioClass_svm_nonleakage_cv.R`
- `README.md`, `AGENTS.md` (repo root): name references updated

Deliberately NOT changed: `docs/session_*.md` and `prompts.md` (historical record), `git_nmt_commandline`
docs (historical), `.Rcheck/` artifacts.

### Decisions

- **No deprecated alias** `zcore_minmax <- zscore_minmax`. Rationale: the only consumer repo
  (`git_nmt_commandline`) never calls the function directly (doc mentions only), and saved model
  RData stays compatible because `.apply_zscore_minmax()` matches on list *fields*
  (`meanX`/`columnSD`/`colMin`/`colMax`), not on the S3 class. Old objects carrying class
  `"zcore_minmax"` simply fall back to `print.default` (cosmetic only). If external users ever
  surface, add `zcore_minmax <- zscore_minmax` plus a `.Deprecated()` shim.
- **No version bump yet.** `DESCRIPTION` still reads `0.8.5-20261209` (the uncommitted leak-fix bump).
  Bump together with the PLS migration below (or now, on request). An exported-function rename is an
  API change and warrants `0.8.6-<date>` by repo convention.

### Verification

| Gate | Result |
|---|---|
| Baseline (pre-rename, installed 0.8.5 build) on the 3 affected test files | 57 + 40 + 17 PASS, 0 FAIL |
| `R CMD INSTALL` post-rename | DONE |
| Post-rename targeted files (incl. `test-rbioClass_plsda_leakfree_cv.R`) | 57 + 40 + 17 + 12 PASS, 0 FAIL |
| **Full suite** (`test_dir`, post-rename install) | **0 FAIL / 0 ERR / 248 PASS / 14 WARN / 0 SKIP** — identical to the 2026-12-09 baseline |
| `grep zcore` over `R/`, `man/`, `NAMESPACE`, `tests/`, `README.md`, `AGENTS.md` | zero remainder |

Not run: `R CMD check` (suite + install used as gates; man pages are roxygen-regenerated).

## Part 2 — Feasibility: replace `center_scale()` with `zscore_minmax()` in `rbioClass_plsda` / `rbioReg_plsr`

**Verdict: yes, feasible, with one structural constraint.** The 2026-12-09 leak fix delegates the
validation-CV transform to `pls::plsr(scale = , center = )` -> `pls::mvrCv`, which can only fit
**center + z-score per segment**. Min-max cannot be expressed there. So:

- The **z-score path** keeps the current `pls::mvrCv` delegation (leak-free, gated by T1-T6 in
  `test-rbioClass_plsda_leakfree_cv.R`). `zscore_minmax()` replaces `center_scale()` everywhere a
  *whole-dataset* transform is computed or stored: the full-model fit data, the stored model
  parameters, and new-data re-application (`roc_auc` / `predict` / perm refits).
- **`minmax = TRUE` with `validation = "CV"` / `"LOO"` must be rejected** (clear `stop()`) in the
  first phase, because per-segment min-max is impossible without reimplementing `mvrCv`.
  `minmax = TRUE` works with `validation = "none"` (all rows are the model's own training data,
  so a whole-dataset fit is leak-free by construction).
- Supporting min-max inside the validation CV (Phase B, optional follow-up) requires a manual
  per-segment loop replicating `mvrCv` semantics (segment assignment, PRESS, adjCV, jackknife,
  `object$validation` structure consumed by `RMSEP` / `ncomp_select` / perm). That is exactly the
  surface where the original leak bugs lived; do not bundle it with this change.

### Design (Phase A)

1. **Formals**: add `zscore = TRUE`, `minmax = FALSE` to `rbioClass_plsda()` / `rbioReg_plsr()`.
   Keep `scale` as a deprecated alias resolved with `missing()`:
   `zscore_eff <- if (!missing(zscore)) zscore else if (!missing(scale)) scale else TRUE`;
   warn (not error) if both given and conflicting, `zscore` wins. Defaults reproduce today's
   behavior exactly (`scale = TRUE` == `zscore = TRUE, minmax = FALSE`). Center-only mode
   (`zscore = FALSE, minmax = FALSE`, i.e. legacy `scale = FALSE`) is preserved as a special case
   (`zscore_minmax()` itself requires at least one of the two flags); implement it with
   `sweep()`-based mean centering and `columnSD = NULL` params.
2. **Modeling input**:
   - default z-score path: unchanged (`X` center-only; `plsr(scale = zscore_eff, center = TRUE)`);
   - `minmax = TRUE` + `validation = "none"`: `X <- zscore_minmax(x, zscore, minmax)$centerX`,
     `plsr(scale = FALSE, center = FALSE)`;
   - `minmax = TRUE` + CV/LOO: `stop()` with a message naming the limitation and the
     `validation = "none"` workaround.
3. **Stored transform**: `out_model$centerX <- zscore_minmax(x, zscore_eff, minmax)` (for the
   center-only case, the hand-built params list above). The `zscore_minmax` result is a field-wise
   superset of `center_scale` output (`centerX`, `meanX`, `columnSD` + new `zscore`, `minmax`,
   `colMin`, `colMax`), so existing consumers at `rbioClass_plsda.R:1901/2201` keep working.
   **Add a legacy `scale <- zscore_eff` field** so pre-existing consumer code (and any saved-script
   habit) that reads `object$centerX$scale` keeps working.
4. **Consumers to update in-package**:
   - `rbioClass_plsda_perm` (both closures, `:741`, `:774`) and `rbioReg_plsr_perm` (`:392`):
     refit passes `zscore = if (is.null(object$centerX$zscore)) object$centerX$scale else object$centerX$zscore`
     and `minmax = isTRUE(object$centerX$minmax)` (the `is.null` branch is the backward-compat path
     for pre-migration saved `rbiomvr` objects). Protocol unchanged: refit on raw `inputX` with the
     same per-segment CV (2026-12-09 fix preserved).
   - `rbioClass_plsda_roc_auc` (`:1911`) and `rbioClass_plsda_predict` (`:2174`): replace
     `t((t(newdata) - object$centerX$meanX) / object$centerX$columnSD)` with
     `.apply_zscore_minmax(newdata, params = object$centerX, verbose = FALSE)` so min-max bounds
     are honored; for legacy objects without `colMin`/`colMax` the helper degrades to z-score only
     (bit-identical to today).
5. **Docs**: roxygen `@param zscore/minmax`, deprecation note on `scale`, the min-max + CV
   limitation, `@details`/`@return`; regenerate `man/`; README changelog entry; version bump.

### Compatibility matrix

| Scenario | Behavior |
|---|---|
| Existing calls (no new args, e.g. all `git_nmt_commandline` R_files, which pass no transform args) | Bit-comparable: z-score code path untouched; stored `centerX` values equal `center_scale`'s up to floating-point noise (base `scale()` SD vs `matrixStats::colSds`, both n-1) |
| Old saved `rbiomvr` RData (no `zscore`/`minmax` fields in `centerX`) | Perm refit + `roc_auc`/`predict` fall back to `scale` / z-score-only re-application |
| New objects read by old package code | `scale` field kept on the stored object; `meanX`/`columnSD`/`centerX` fields unchanged in name and meaning |
| `minmax = TRUE` + CV/LOO | Designed error, no silent leak |

### Test / verification gates for the implementation

- New test file (e.g. `test-rbioClass_plsda_zscore_minmax.R`), classification + regression twins:
  - P1 default-path artifact equality vs the current build (coefficients, `validation$PRESS`,
    stored `centerX$meanX/columnSD` within 1e-10);
  - P2 stored-field compatibility (new fields present; legacy `scale` field == `zscore`; a
    field-stripped legacy object still refits through the perm fallback);
  - P3 `minmax = TRUE, validation = "none"`: coefficients equal a manual
    `zscore_minmax` pre-transform + `plsr(scale = FALSE, center = FALSE)`; `roc_auc`/`predict`
    new-data re-application equals manual `.apply_zscore_minmax` with bounds;
  - P4 `minmax = TRUE` + `validation = "CV"`/`"LOO"` -> `expect_error`;
  - P5 `scale = FALSE` center-only path equals `center_scale(x, scale = FALSE)$centerX` (and the
    current implementation's output);
  - P6 `zscore = FALSE, minmax = TRUE` (min-max only) full fit.
- Existing T1-T6 (`test-rbioClass_plsda_leakfree_cv.R`) must pass **unchanged** — they are the
  leak-free gate.
- Full suite: 0 FAIL (baseline 248 PASS / 14 WARN before this change, +new expectations).
- Repo canaries (`git_nmt_commandline/data/leakage_canary/`): classification CV-only
  (`train_class.sh ... -l -x`) and RG1 (`train_reg.sh -x -l`, `canary_reg_group.csv`) must run
  unmodified; stored `plsda_m_optim`/`plsr_m_optim` validation PRESS must equal the 0.8.5-build
  values (the default path is untouched, so max|delta| should be ~0, tolerance 1e-10).

### Phase B (optional, not in this change)

Min-max inside the validation CV via a manual per-segment loop replicating `mvrCv`
(`pls:::cvsegments` assignment, per-segment `zscore_minmax` fit on training rows, PRESS/adjCV/
jackknife, `object$validation` structure). Only attempt with T1-T6-style manual-PRESS equality
gates extended to min-max, and only if a real use case appears.

## Part 3 — Implementation prompt (for a future session)

```text
Implement Phase A of the PLS-DA/PLSR zscore_minmax migration in the RBioFS package
(~/Documents/git_repo/git_RBioFS, nightly branch). Design and rationale:
git_nmt_commandline/docs/sessions/session-20261210-pls_zscore_minmax_plan_and_zcore_typo_rename.md
(Part 2). The function was renamed zcore_minmax -> zscore_minmax on 2026-12-10 (typo fix);
use the new name everywhere.

Scope (RBioFS only; do NOT touch git_nmt_commandline except docs):

1. rbioClass_plsda() and rbioReg_plsr() (R/rbioClass_plsda.R, R/rboReg_plsr.R):
   - Add formals zscore = TRUE, minmax = FALSE (keep the existing `scale` formal as a
     deprecated alias). Resolve with missing(): zscore_eff <- if (!missing(zscore)) zscore
     else if (!missing(scale)) scale else TRUE. If both zscore and scale are explicitly
     supplied and differ, warning() and zscore wins. minmax_eff <- minmax.
   - Keep the existing leak-free validation-CV code path EXACTLY as-is for the z-score
     cases (X = center-only via sweep; plsr(..., scale = zscore_eff, center = TRUE),
     segment.type = segments.type). The 2026-12-09 fix (T1-T6 in
     tests/testthat/test-rbioClass_plsda_leakfree_cv.R) is the gate; do not regress it.
   - Center-only case (zscore_eff = FALSE, minmax_eff = FALSE): X = sweep(x, 2, colMeans(x), "-")
     (NEVER x - colMeans: column-recycling bug, RC3); keep plsr(center = TRUE, scale = FALSE).
   - minmax_eff = TRUE and validation != "none": stop() with a message stating that
     pls::mvrCv fits per-segment center + z-score only, so min-max validation CV is
     unsupported, and naming validation = "none" as the alternative.
   - minmax_eff = TRUE and validation = "none": X <- zscore_minmax(x, zscore = zscore_eff,
     minmax = TRUE)$centerX; call plsr(..., scale = FALSE, center = FALSE, ...).
   - Stored transform: out_model$centerX <- zscore_minmax(x, zscore = zscore_eff,
     minmax = minmax_eff) for the non-center-only cases; for center-only build the params
     list by hand (centerX = centered matrix, meanX = colMeans, columnSD = NULL,
     zscore = FALSE, minmax = FALSE, colMin = NULL, colMax = NULL, n.na = 0,
     class "zscore_minmax"). In ALL cases append the legacy field
     centerX$scale <- zscore_eff so old consumer code keeps working.
2. Perm twins: rbioClass_plsda_perm (both by_y_func / by_feature_per_y_func closures,
   ~lines 741/774) and rbioReg_plsr_perm (~line 392): refits currently pass
   scale = object$centerX$scale. Change to pass
   zscore = if (is.null(object$centerX$zscore)) object$centerX$scale else object$centerX$zscore
   and minmax = isTRUE(object$centerX$minmax). The is.null branch is the backward-compat
   path for pre-migration saved objects. Protocol stays: refit on raw object$inputX with
   the same validation method/segments.
3. New-data re-application: rbioClass_plsda_roc_auc (~line 1911) and rbioClass_plsda_predict
   (~line 2174): replace t((t(newdata) - object$centerX$meanX) / object$centerX$columnSD)
   with .apply_zscore_minmax(newdata, params = object$centerX, verbose = FALSE).
4. Roxygen for both main functions: @param zscore / @param minmax (mirror rbioClass_svm's
   wording), deprecation note on `scale` (precedent: the -k alias in git_nmt_commandline),
   the min-max + CV/LOO limitation, updated @details and @return (centerX is now a
   zscore_minmax result). Regenerate man/ with roxygen2::roxygenise(roclets = "rd").
5. Tests: new file RBioFS/tests/testthat/test-rbioClass_plsda_zscore_minmax.R with the
   P1-P6 gates listed in the session summary (Part 2), classification + regression twins.
   Use sweep() for every manual transform. Use the same data/seed style as
   test-rbioClass_plsda_leakfree_cv.R. T1-T6 must pass unchanged.
6. Version bump DESCRIPTION 0.8.5-20261209 -> 0.8.6-<date> (exported-API addition +
   deprecation); README.md changelog entry; update git_RBioFS AGENTS.md if it describes
   the PLS transform behavior.

Verification gates (all must pass before declaring done):
- R CMD INSTALL; full testthat suite from RBioFS/tests: 0 FAIL (baseline 248 PASS / 14 WARN).
- Default-path equality: for a fixed seed, coefficients + validation$PRESS + stored
  centerX$meanX/columnSD equal the pre-change build within 1e-10 (P1).
- git_nmt_commandline canaries run unmodified (no new args): classification CV-only
  (train_class.sh ... -l -x, canary_group.csv) and RG1 (train_reg.sh -x -l,
  canary_reg_group.csv); stored plsda_m_optim / plsr_m_optim validation PRESS equals the
  current 0.8.5-build values within 1e-10.
- No commit unless explicitly requested.
```

## Not done / follow-ups

- PLS migration itself (Part 2/3) not implemented; this session delivered the plan + the rename.
- No commits in either repo (policy: commit only on request). The rename adds to the existing
  uncommitted 2026-12-09 leak-fix changes in git_RBioFS.
- `R CMD check` not run (install + full suite used as gates).
- Version bump deferred to the PLS migration session (or do it now on request).
- Phase B (min-max inside validation CV) remains optional/future.