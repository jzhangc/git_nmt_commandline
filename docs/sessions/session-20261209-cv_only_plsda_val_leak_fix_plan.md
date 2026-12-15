# CV-only PLS-DA validation leak (residual R1): assessment and fix plan

Date: 2026-12-09
Scope: `cv_plsda_val_svm.R` + `cv_reg_plsr_val_svm.R` (repo) and
`rbioClass_plsda` / `rbioReg_plsr` + their permutation twins (RBioFS package,
sibling repo `~/Documents/git_repo/git_RBioFS`).
Task: assess the last known residual leak flagged in
`docs/sessions/session-20261130-k_option_deprecation.md` ("CV-only PLS-DA validation:
package-side mean-only leak, residual R1, unchanged"; first documented in
`docs/sessions/session-20261128-leakage_group_awareness.md`, carried in `AGENTS.md`)
and produce an implementation plan. This session is assessment + plan only;
the fix is implemented from the Phase 1-3 prompts below.

## Verdict

1. **The leak is real and is now precisely characterized.** In CV-only mode,
   the PLS-DA/PLSR *validation CV* (the RMSEP curve used for ncomp selection,
   and the permutation-test statistic) runs on the **whole-dataset z-score
   used as-is**: both the per-feature mean and the per-feature SD are fitted
   on all rows, including the rows held out in each validation segment. The
   2026-11-28 doc called this a "mean-only leak" from the package's
   unconditional internal centering; the forensics below show the *entire*
   z-score (mean + SD) is used as-is, because `center = FALSE` is also
   hardcoded (it flows `plsr` -> `mvr` -> `mvrCv` `...` -> the PLS fit
   function, disabling its per-segment re-centering).
2. **It is fixable in the package, in ~10 lines, without changing the final
   model artifact.** `pls::mvrCv` already implements per-segment SD (fit on
   the segment's training rows) and the fit function already re-centers per
   segment; RBioFS simply switches both off (`scale = FALSE, center = FALSE`)
   after pre-baking whole-dataset statistics into X. Enabling them and
   passing center-only X makes the validation CV an *exact* per-segment
   train-only z-score (verified: 5e-15 agreement with a manual
   per-segment computation), while the full-model fit stays bit-identical
   (verified: 3e-16 coefficient difference).
3. **Secondary latent defects found in the same code (fix alongside, they sit
   on the edited lines):** (a) `segments.type` is silently dropped by the
   `pls` plumbing (`mvr` forwards `...` to `mvrCv`, whose formal is
   `segment.type` — name mismatch) so validation segments are **always
   random** regardless of the argument; (b) the permutation twins read
   `object$out_model$validation_segments_type` — a field that does not exist
   (always NULL; only harmless today because of defect (a)); (c) `rbioReg_plsr_perm`
   references an undefined `perm.method` in its verbose branch (never hit:
   all callers pass `verbose = FALSE`).
4. **Scope of impact after the fix:** only the validation statistics change
   (RMSEP/adjCV values, and therefore occasionally the selected ncomp, and
   the permutation statistic). Final model artifacts (coefficients,
   predictions, score/VIP plots) are unchanged for 2-class and 1-response
   data; the only theoretical artifact edge is multi-class with
   `ncomp < nclasses - 1` (component re-rotation; documented in Notes).
   Regular-mode PLS-DA/PLSR validation (`plsda_val_svm.R` /
   `reg_plsr_val_svm.R`) runs on training rows only — never a leak — and its
   scripts are **not modified** (their pre-z-score defines the artifact
   there); their validation CV automatically becomes per-segment.

## Root cause (evidence)

### RC1. Whole-dataset z-score baked in before the validation CV

Call chain, CV-only mode (`train_class.sh -x`):

```
cv_ml_svm.R:  ml_dfm <- whole-dataset transform (config minmax/zscore; no-op if both flags off)
              svm_m <- rbioClass_svm(x = transformed features)   # saved to model RData
cv_plsda_val_svm.R:110-113:
              x <- svm_m$inputX                # transformed features, ALL rows
              x <- center_scale(x)$centerX     # whole-dataset z-score (repo)
              rbioClass_plsda(x, y, ..., validation = "CV", segments = 10)
rbioClass_plsda (RBioFS R/rbioClass_plsda.R):
              centered_X <- center_scale(x, scale = scale)   # L73: whole-data center+scale again (no-op on z-scored input)
              plsr(..., scale = FALSE, center = FALSE,       # L86-93: disables ALL per-segment statistics
                   validation = validation, segments = ...)
pls::plsr -> pls::mvr -> pls::mvrCv:
              mvrCvSeg:  Xtrain <- X[-seg]
                         if (scale) { sdtrain <- sd(Xtrain); Xtrain <- Xtrain/sdtrain; Xtest <- X/sdtrain }
                         fit <- fitFunc(Xtrain, Y[-seg], ncomp, stripped = TRUE, ...)   # ... carries center = FALSE
                         Xtest <- Xtest - fit$Xmeans     # fit$Xmeans = 0 when center = FALSE
                         pred <- Xtest %*% coef + Ymeans
```

Two hardcodes kill both per-segment mechanisms:

- `scale = FALSE` (passed to `plsr`): `mvrCvSeg`'s per-segment SD block is
  never executed. The only SD in play is the whole-dataset one baked into X.
- `center = FALSE` (passed to `plsr`, stored in `mvr`'s own formal, then
  forwarded via `...` into `mvrCv`'s dots and into `fitFunc`): the fit
  function sets `Xmeans = 0`, `Ymeans = 0`, so `mvrCvSeg` never re-centers
  per segment either.

Net effect: each validation segment is predicted with the **whole-dataset**
transform (mean + SD), i.e. the held-out rows contributed to their own
prediction parameters. That is the leak. (`cv_reg_plsr_val_svm.R` +
`rbioReg_plsr` are line-for-line the same pattern.)

### RC2. `segments.type` silently dropped (always random)

`rbioClass_plsda` passes `segments.type = <val>` to `plsr`. `mvr` has no such
formal (it goes into `...`), and the CV branch calls
`mvrCv(X, Y, ..., scale = sdscale, center = center, ...)`. `mvrCv`'s formal
is `segment.type` (singular). `segments.type` matches no formal (partial
matching is a prefix test on the *argument* name; "segments.type" is a prefix
of neither "segments" nor "segment.type") so it falls into `mvrCv`'s dots
and is ignored; `segment.type` stays at its default `"random"`.
Empirical: passing `segments.type = "consecutive"` produced random segments.
Consequence: no behavior change for existing runs (no caller in this repo
sets it — config only carries `plsda_validation` + `plsda_validation_segment`),
but it blocks deterministic validation canaries and masks defect (b) below.

### RC3. Empirical proof (probe)

Probe:
`/private/var/folders/h0/y9lck4c90jzgw8k3xs0h6zlc0000gn/T/opencode/plsda_leak_probe.R`
(n = 100, p = 5, seed 42, 2-class with a planted signal in feature 1,
`rbioClass_plsda(ncomp = 2, validation = "CV", segments = 10, method = "oscorespls")`,
segments read back from `m$validation$segments`):

| Quantity | Value | Meaning |
|---|---|---|
| max\|package PRESS − manual A\| | **1.4e-14** | manual A = "whole-dataset z-score used as-is, no per-segment stats" → **exactly** the current behavior (root cause confirmed) |
| max\|package PRESS − manual B\| | 2.75 | manual B = honest per-segment z-score → differs (leak magnitude, data-dependent direction) |
| max\|fixed-prototype PRESS − manual B\| | **5.3e-15** | fixed prototype = center-only X + `plsr(scale = TRUE, center = TRUE)` → **exactly** the honest per-segment computation (fix design confirmed) |
| max\|fixed-prototype full-fit coefs − current-path coefs\| | **2.8e-16** | artifact bit-identical (the stored `Ymeans` shifts by 0.5 for balanced one-hot dummies but is exactly compensated in predictions) |

Pitfall hit while building the probe (keep this in mind when implementing
the tests): `x[tr, ] - mu_tr` with `mu_tr` a length-p vector recycles
**column-major down the rows** — it is *not* per-column centering. Use
`sweep(x[tr, ], 2, mu_tr, "-")` (same class of bug documented in
`docs/sessions/session-20261128-leakage_group_awareness.md`, "R gotchas"). Manual A in
the probe was immune (it used base `scale()` and no manual centering); the
first manual B was silently wrong until switched to `sweep()`.

### Why the fix belongs in the package (not the repo)

The validation CV loop lives inside `pls::plsr`/`mvrCv`; the repo cannot
re-segment it. Re-implementing the CV in `R_files` would duplicate the
package (and the permutation twins would still run the old protocol),
violating the repo's pattern of deferring modeling to RBioFS. The
`dat_transform.R` precedent (`group_aware_svm_cv`) exists only because the
package variant could not be patched the same way; here the package
mechanism already exists and only needs enabling.

## Fix design

### The invariant transform identity (why the artifact is unchanged)

Per-segment transform after the fix, for segment s with train rows T_s:

```
input to plsr:          Xc = x - mu_all                (center only)
mvr full fit:           Xc / sd_all  -> fit on (x - mu_all)/sd_all   == today's artifact
mvrCvSeg, segment s:    Xs_train = (Xc[T_s] - mu_s(Xc)) / sd_s(Xc)
                        where mu_s(Xc) = mu_s(x) - mu_all, sd_s(Xc) = sd_s(x)
                        =>  Xs = (x - mu_s(x)) / sd_s(x)   for both train and test rows
```

i.e. the validation CV applies the **exact** per-segment train-only
z-score, and the full model applies the exact whole-dataset z-score —
identical to today's artifact. (Verified numerically above.)

### Change 1 — `rbioClass_plsda` (RBioFS `R/rbioClass_plsda.R`, L70-99)

```r
  ## data processing
  # X: center ONLY. Do not bake whole-dataset scaling into X: the validation
  # CV (pls::mvrCv) fits the SD per segment on the segment's training rows
  # (scale = <scale>), and the fit function re-centers per segment
  # (center = TRUE reaches it via the ... dots), so the CV uses per-segment
  # training-only statistics (leak-free). The full model fit applies the same
  # center + scale on all rows, which is correct: all rows are the model's
  # own training data in this call.
  if (verbose) cat(paste0("data centered (scale option ", ifelse(scale, "\"ON\" ", "\"OFF\" "), "applied to the full model only) prior to modelling..."))
  X <- center_scale(x, scale = FALSE)$centerX
```

```r
  if (validation == "LOO") {
    out_model <- plsr(Y ~ X, data = model_dfm, ncomp = ncomp,
                      method = method, scale = scale, center = TRUE,
                      validation = validation, jackknife = TRUE, ...)
  } else {
    out_model <- plsr(Y ~ X, data = model_dfm, ncomp = ncomp,
                      method = method, scale = scale, center = TRUE,
                      validation = validation, segments = segments,
                      segment.type = segments.type, jackknife = TRUE, ...)
  }
  out_model$centerX <- center_scale(x, scale = scale)  # whole-dataset transform = full-model fit data (API: perm refits, roc newdata centering)
```

Notes:

- `segment.type = segments.type` (singular) is the RC2 fix: the value now
  reaches `mvrCv`'s formal. Keep the user-facing argument name
  `segments.type` unchanged.
- The `segments.type <- NA` line in the LOO branch is dead code — delete it.
- `out_model$centerX` keeps its **old semantics** (whole-dataset
  center+scale of the model-fit data). Do not change it:
  `rbioClass_plsda_roc_auc` (L1904/L2167) divides newdata by
  `centerX$meanX`/`centerX$columnSD`, and external projects consume it.

### Change 2 — `rbioReg_plsr` (RBioFS `R/rboReg_plsr.R`, L63-92)

Identical pattern: `X <- center_scale(x, scale = FALSE)$centerX`; both `plsr`
calls get `scale = scale, center = TRUE` (the CV branch additionally
`segment.type = segments.type`); `out_model$centerX <-
center_scale(x, scale = scale)` kept.

### Change 3 — permutation twins (protocol consistency)

`rbioClass_plsda_perm` (`R/rbioClass_plsda.R`, `by_y_func` L733-737 and
`by_feature_per_y_func` L755/L766-770) and `rbioReg_plsr_perm`
(`R/rboReg_plsr.R` L384-388): refits currently run on
`object$centerX$centerX` with `scale = FALSE`. Under the new package
behavior that keeps the full fit identical but leaves the *permutation
validation CV* on the old whole-data-SD protocol (mismatch with the
original model's now-honest CV). Change both refits per function to:

```r
x = object$inputX, ..., scale = object$centerX$scale
```

(plus, in `by_feature_per_y_func`: `sub_dat <- object$inputX[which(object$inputY == m), ]`).
Full fit of each refit then equals the original model's fit exactly
(same data, same center+scale), and the refit CV equals the original CV
protocol (per-segment). Also fix the broken field reference on the same
lines: `object$out_model$validation_segments_type` ->
`object$validation_segments_type` (the field `rbioClass_plsda` actually
stores, L99). Update the roxygen "Data for permutation are
object$centerX$centerX" lines and the inline `# NOTE: the x data is already
scaled and centred` comments accordingly. Compatibility: on **pre-fix**
saved models `centerX$scale` still exists (same structure), and the refit on
raw `inputX` with `scale = TRUE` reproduces the old full fit — so the new
perm code is correct on old and new objects.

### Change 4 — repo scripts (git_nmt_commandline)

- `R_files/cv_plsda_val_svm.R` L110-113: delete the line
  `x <- center_scale(x)$centerX`; pass raw `svm_m$inputX`. (After Change 1
  this is mathematically identical for the artifact — the package's
  whole-dataset z-score of `T(x)` equals the old z-score(z-score(T(x))) —
  and removes the line a future audit would flag as a whole-dataset
  transform.)
- `R_files/cv_reg_plsr_val_svm.R` L110-112: same deletion.
- `R_files/plsda_val_svm.R`, `R_files/reg_plsr_val_svm.R`: **no change**
  (regular mode; see Verdict 4).

### What changes / what does not

| Quantity | CV-only | Regular mode |
|---|---|---|
| Final PLS-DA/PLSR model (coefficients, predictions) | unchanged (2-class & 1-response exact; multi-class `ncomp < K-1`: possible component re-rotation, see Notes) | unchanged |
| Score plot / VIP plot | unchanged (same caveat) | unchanged |
| Validation RMSEP/adjCV (ncomp selection input) | changes (honest per-segment values; direction data-dependent) | changes slightly (per-segment on the training-set input) |
| Selected ncomp (and the `plsda_m_optim` artifact) | may change when the RMSEP curve crosses differently | same caveat |
| Permutation p-value | protocol-consistent; statistic values change with the RMSEP | same |
| `object$centerX` (API) | unchanged semantics | unchanged |

## Phase 1 prompt: RBioFS package fixes

Work in `~/Documents/git_repo/git_RBioFS`. Implement Changes 1-3 exactly as
specified above. No other behavior changes.

### 1.1 `rbioClass_plsda` (R/rbioClass_plsda.R)

Apply Change 1: center-only modeling input; `plsr(..., scale = scale,
center = TRUE, ...)` in both branches; `segment.type = segments.type` in the
CV branch; delete the dead `segments.type <- NA` line; keep
`out_model$centerX <- center_scale(x, scale = scale)`.

### 1.2 `rbioReg_plsr` (R/rboReg_plsr.R)

Apply Change 2 (identical pattern).

### 1.3 Permutation twins

Apply Change 3 to `rbioClass_plsda_perm` (both `by_*_func` closures) and
`rbioReg_plsr_perm` (`by_y_func`): refits on `object$inputX` with
`scale = object$centerX$scale`; `object$out_model$validation_segments_type`
-> `object$validation_segments_type`; update the roxygen "Data for
permutation..." lines and inline NOTE comments. Do **not** touch the
regression perm's verbose-branch `perm.method` reference (pre-existing,
masked by `verbose = FALSE` everywhere; out of scope — see Notes).

### 1.4 Roxygen

`rbioClass_plsda` / `rbioReg_plsr` `@details`: replace
"The function always centers the data." with the new semantics: the full
model is fit on the whole-dataset center(+scale); the validation CV
(CV/LOO) uses center and scale fit **per segment on the segment's training
rows only** (leak-free). Also update the `@return` `centerX` line
("centered X data if applicable, with scale option") to "whole-dataset
center(+scale) of the model-fit data". Regenerate `man/` (roxygen2) since
comments change.

### 1.5 New regression tests: `tests/testthat/test-rbioClass_plsda_leakfree_cv.R`

Mirror the style of `test-rbioClass_svm_nonleakage_cv.R`. Tests:

- **T1 (classification, the fix):** n = 100, p = 5, `set.seed(42)`,
  `x[, 1] <- x[, 1] + ifelse(1:n <= n/2, 1, -1)`, balanced 2-class y;
  `m <- rbioClass_plsda(x, y, ncomp = 2, validation = "CV", segments = 10,
  method = "oscorespls", verbose = FALSE)`; read `segs <-
  m$validation$segments`, `Y <- m$dummy_y`; accumulate manual per-segment
  PRESS with `sweep()` centering (NEVER `x[tr, ] - mu_tr` — column-major
  recycling pitfall, see RC3) and
  `pls:::oscorespls.fit(Ztr, Y[tr, ], 2, stripped = TRUE, maxit = 10000)`;
  `expect_lt(max(abs(press - m$validation$PRESS)), 1e-8)`.
- **T2 (regression twin):** same shape, continuous y (e.g. linear
  combination of 2 features + noise), `rbioReg_plsr(ncomp = 2, ...)`,
  manual loop with `ncol(Y) = 1`; same expectation.
- **T3 (artifact invariance, both):** `m_new <- rbioClass_plsda(x, y,
  ncomp = 1, validation = "none", verbose = FALSE)` vs the legacy path
  `pls::plsr(Y ~ X, data = dfm, ncomp = 1, method = "oscorespls", scale =
  FALSE, center = FALSE, validation = "none", maxit = 10000)` with
  `dfm$X <- scale(x)` and the dummy Y; expect coefficients equal within
  1e-10; predictions on a fresh 10-row `newx` equal within 1e-10 using the
  package's manual centering path: `(newx - meanX)/columnSD %*% coef +
  Ymeans` for the new object, `scale(newx) %*% coef` for the legacy one.
  (Do **not** use `predict.mvr` — it does not re-scale newdata.)
- **T4 (perm protocol):** on a T1-style object,
  `rbioClass_plsda_perm(object = m, nperm = 2, parallelComputing = FALSE,
  perm.plot = FALSE, verbose = FALSE)` must not error; then verify that the
  refit *protocol* used by the perm code reproduces the original fit:
  `pm <- rbioClass_plsda(x = m$inputX, y = m$inputY, ncomp = m$ncomp,
  scale = m$centerX$scale, validation = m$validation_method,
  segments = length(m$validation$segments), verbose = FALSE)`;
  `expect_lt(max(abs(pm$coefficients - m$coefficients)), 1e-10)` (same data
  + same transform => same fit; this is exactly what each perm iteration now
  runs, modulo the y permutation).
- **T5 (segments.type honored, RC2 fix):** n = 30, k = 5;
  `segments.type = "interleaved"` ->
  `expect_equal(unlist(m$validation$segments), unlist(pls:::cvsegments(30, 5, type = "interleaved")))`;
  same for `"consecutive"`. (Reference = the actual `pls` internal, not
  hardcoded rows.)
- **T6 (LOO, cheap):** n = 30, `validation = "LOO"`; manual
  leave-one-out per-row z-score loop; same 1e-8 expectation. (Optional if
  runtime is a concern — LOO on n = 30 is fast.)

### 1.6 Version bump, reinstall, package verification

- `RBioFS/DESCRIPTION`: `Version: 0.8.4-20261208` -> `0.8.5-<YYYYMMDD>`.
- `R CMD INSTALL RBioFS` (system library).
- Fresh session: `packageVersion("RBioFS")` is the new version;
  `deparse(RBioFS::rbioClass_plsda)` shows `center_scale(x, scale = FALSE)`,
  `scale = scale, center = TRUE`, `segment.type = segments.type`.
- Full suite: `Rscript -e 'testthat::test_local("~/Documents/git_repo/git_RBioFS/RBioFS")'`
  — all existing tests (baseline 226+ PASS / 0 FAIL as of 0.8.4) plus T1-T6
  green. If any existing test asserts on PLS-DA validation RMSEP values or
  on `centerX` content, re-baseline it only if the change is exactly the
  documented per-segment semantics; anything else is a real regression.

Phase 1 done when: suite green, installed version bumped, deparse checks pass.

## Phase 2 prompt: repo changes (git_nmt_commandline)

Work in the repo root. `R CMD INSTALL` the Phase 1 build first.

### 2.1 `R_files/cv_plsda_val_svm.R` (L110-113)

Delete `x <- center_scale(x)$centerX`; `x <- svm_m$inputX` now feeds
`rbioClass_plsda` directly. Add a one-line comment: whole-dataset transform
for the model fit and per-segment transform for the validation CV are both
applied inside the package (RBioFS >= 0.8.5); passing raw features keeps the
validation leak-free.

### 2.2 `R_files/cv_reg_plsr_val_svm.R` (L110-112)

Same deletion + comment.

### 2.3 `AGENTS.md`

In the "Known residual leakage" paragraph, replace the
`cv_plsda_val_svm.R` sentence with: CV-only PLS-DA/PLSR validation is now
leak-free (2026-12-09, RBioFS 0.8.5): the validation CV uses per-segment
center+scale fit on each segment's training rows only; the repo scripts
pass raw features (`svm_m$inputX`); the whole-dataset transform applies to
the final model fit only (all data = its training set). State that the full
classification + regression SVM/PLS paths are now all leakage-proof and
group-aware.

### 2.4 `README.md`

New changelog entry `0.5.x-<YYYYMMDD>`: CV-only PLS-DA/PLSR validation
leak fixed (RBioFS 0.8.5); `cv_plsda_val_svm.R` / `cv_reg_plsr_val_svm.R`
no longer pre-z-score; validation RMSEP/ncomp-selection values change by
design (honest per-segment transform); final model artifacts unchanged.

## Phase 3 prompt: verification matrix

Scratch dir under
`/private/var/folders/h0/y9lck4c90jzgw8k3xs0h6zlc0000gn/T/opencode/plsdafix/`.

### V1. Old-vs-new equivalence probe (decisive)

Re-run the probe of RC3 against (a) the pre-fix installed build (rebuild
from git if needed, or stash) and (b) the new build:
- old build: max|PRESS − manual A (whole-data z as-is)| < 1e-8 (leak present);
- new build: max|PRESS − manual B (per-segment z)| < 1e-8 (leak gone);
- both builds: full-fit coefficients equal within 1e-12 (artifact invariant).

### V2. Runtime, classification CV-only

```bash
cd /Users/jingzhang/Documents/git_repo/git_nmt_commandline
T=/private/var/folders/h0/y9lck4c90jzgw8k3xs0h6zlc0000gn/T/opencode/plsdafix
mkdir -p $T/p1
bash train_class.sh -i data/leakage_canary/canary_data/canary_group.csv \
  -s subjectid -g groupid -c "TC-HC" -l -x -o $T/p1   # expect exit 0
```
Then an R check: load `$T/p1/OUTPUT/cv_only_canary_group_final_plsda_model.Rdata`
(object `plsda_m_optim`); using `plsda_m_optim$inputX`, `$inputY`,
`$validation$segments`, recompute the manual per-segment PRESS (T1 code) and
assert agreement < 1e-8. This verifies the end-to-end pipeline (the PLS-DA
model RData carries `inputX`/`inputY` set by `rbioClass_plsda`).

### V3. Runtime, regression CV-only

```bash
mkdir -p $T/p2
# -s and -y are mandatory for train_reg.sh; effort is numeric (0/1) in this file
bash train_reg.sh -i data/2_tabular/working_el_rev2_effort.csv \
  -s subjectid -y effort -x -l -o $T/p2   # expect exit 0
```
Same R check on `$T/p2/OUTPUT/cv_only_<base>_final_plsr_model.Rdata`
(`plsr_m_optim`).

### V4. Artifact invariance, old vs new, same canary

Run V2 with the pre-fix build into `$T/p1_old` (and V3 into `$T/p2_old`
first, before installing the new build), then compare:
`plsda_m_optim$coefficients` / `plsr_m_optim$coefficients` between old and
new runs equal within 1e-12. (Permutation p-values: classification RData
saves `plsda_m_optim` only — the perm summary is in the console log;
regression RData saves `plsr_m_optim_perm`. Compare old vs new perm p in the
logs as an order-of-magnitude sanity check; exact equality is not expected:
segments are random draws and the statistic protocol changed.)

### V5. Permutation sanity (cheap)

On `canary_uk` (signal): CV-only run, expect permutation p < 0.05. On a null
dataset (generate: features independent of a random 2-class label, seed
fixed): p not < 0.05 at `plsda_perm_n = 99` (default config). Optional if
time-constrained; T4 covers the protocol consistency at unit level.

### Done criteria (all must hold)

1. Package suite green including T1-T6; installed version 0.8.5-<date>.
2. V1: old build matches manual A; new build matches manual B; artifact
   coefficients invariant (1e-12).
3. V2 + V3: exit 0; end-to-end PRESS == manual per-segment (< 1e-8).
4. V4: final-model coefficients old == new (1e-12).
5. AGENTS.md + README updated; no other residual-leak item in AGENTS.md
   references the PLS-DA validation.

## Notes / known non-issues

- **RMSEP direction is data-dependent.** In the RC3 probe the honest CV came
  out *lower* than the leaky one; in general the leak inflates RMSEP only
  when whole-data statistics happen to mis-scale held-out segments. Do not
  assert a direction in tests — assert equivalence to the manual
  per-segment computation.
- **Multi-class edge (only artifact risk).** With >= 3 classes and
  `ncomp < nclasses - 1`, `center = TRUE` changes the fit function's
  response initialization (`which.max(colSums(Y*Y))` on centered vs raw
  one-hot Y), so the deflation order — and hence truncated components and
  predictions — can differ from pre-fix models. For 2-class (ncomp = 1) and
  1-response regression the full fit is bit-identical (T3 pins this). All
  repo canaries are 2-class.
- **`rbioReg_plsr_perm` verbose bug (pre-existing, out of scope).** L405
  prints `perm.method`, which does not exist in that function's signature;
  only surfaces with `verbose = TRUE`, which no caller uses. Fix separately
  if/when the regression perm gets a verbose caller.
- **`segments.type` now works.** No existing caller sets it (config carries
  only the segment count), so enabling it changes no existing run; it is
  required for deterministic validation canaries (T5).
- **Old saved PLS-DA/PLSR model RData:** the new permutation code is
  consistent with pre-fix objects (see Change 3 compatibility note).
- **Reproducibility of segments:** the CV segment draw is a single
  `sample(1:N)` inside `pls::cvsegments` with no dedicated seed parameter;
  the repo scripts' `set.seed(RANDOM_STATE)` still makes a full run
  reproducible (fixed RNG consumption before the draw). Unchanged by this
  fix.
