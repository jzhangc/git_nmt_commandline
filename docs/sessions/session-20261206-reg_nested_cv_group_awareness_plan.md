# Regression nested CV / final-CV estimate: assessment of the recommended fix + implementation plan

Date: 2026-12-06
Scope: `R_files/reg_ml_svm.R`, `R_files/reg_ml_svm_nofs.R`, `R_files/cv_reg_ml_svm.R`,
`R_files/cv_reg_ml_svm_nofs.R`, `R_files/dat_transform.R`, plus a new regression
canary in `data/leakage_canary/`. Covers both regression pipelines
(`train_reg.sh`, `connectivity_ml_reg.sh` — they share these R files, verified:
`train_reg.sh:19`, `connectivity_ml_reg.sh:19`).
Source of the recommendation: `docs/sessions/session-20261130-k_option_deprecation.md`,
Residuals ("Regression nested CV / final-CV estimate"), which references residual
R2 in `docs/sessions/session-20261128-leakage_group_awareness.md`.
Task: assess the recommendation, plan the fix, and provide a self-contained
implementation prompt (section 3). No code was changed in this session.

## 1. Assessment of the recommendation

The recommendation states: the regression scripts "still use the base
`rbioClass_svm_ncv_fs` (row-level outer folds, no `sampleIds`) and compute
`svm_m_cv` on pre-transformed data — the same pre-audit pattern documented as
R2 … `group_aware_svm_cv()` is ready to apply the same way."

**Verdict: the fix is correct and needed; the scope is wider than the two named
files; and the "ready to apply the same way" claim is FALSE as-is.**
`group_aware_svm_cv()`/`make_cv_folds()` are classification-only in three
concrete ways; one of them makes the helper *catastrophically* wrong for
continuous y (all rows land in one fold), so a regression branch of the helper
must be written before it can be applied to the regression scripts.

### 1.1 The pre-audit pattern is confirmed in ALL FOUR regression scripts

The recommendation names `reg_ml_svm.R` / `cv_reg_ml_svm.R`, but the R2 it
references is worded "`reg_ml_svm*`, `cv_reg_*`" — the asterisks cover the
`-nofs` twins, and all four carry the pattern (line numbers current as of
2026-12-06):

| Script (mode) | Nested CV | `svm_m_cv` | Transform placement |
|---|---|---|---|
| `reg_ml_svm.R` (regular) | base `rbioClass_svm_ncv_fs`, no `sampleIds` (`:170`) | `rbioClass_svm_cv` on **pre-transformed** `svm_training` (`:255-262`) | correct (train-only fit, `:142-151`) |
| `reg_ml_svm_nofs.R` (regular, `-l`) | n/a (no FS) | `rbioClass_svm_cv` on pre-transformed data (`:176-183`) | correct (`:142-151`) |
| `cv_reg_ml_svm.R` (CV-only, `-x`) | base `rbioClass_svm_ncv_fs`, no `sampleIds` (`:142`) | `rbioClass_svm_cv` on pre-transformed data (`:225-232`) | **whole-dataset fit applied BEFORE the nested CV** (`:118-128`) — leak into the nested-CV estimate |
| `cv_reg_ml_svm_nofs.R` (CV-only, `-x -l`) | n/a (no FS) | `rbioClass_svm_cv` on pre-transformed data (`:145-152`) | whole-dataset fit before modelling (`:118-128`; harmless for the artifact, wrong input for the CV estimate) |

So: the nested-CV half of the recommendation applies to the two main scripts;
the `svm_m_cv` half applies to all four. The classification precedent (1128
audit) fixed all four classification scripts the same way — the regression fix
should mirror that 1:1.

### 1.2 "group_aware_svm_cv() is ready to apply the same way" is false as-is

Three defects in `R_files/dat_transform.R` (current state):

1. **`make_cv_folds()` is broken for continuous y** (`dat_transform.R:100-121`).
   It stratifies by `factor(y)`: for continuous y with distinct values every
   level has exactly one row, and `rep_len(1:k, 1)` = 1, so **every row is
   assigned to fold 1**. Empirically verified this session (R 4.6):

   ```r
   source("R_files/dat_transform.R"); set.seed(1)
   y <- rnorm(20); ids <- paste0("s", 1:20)
   table(make_cv_folds(ids, y, 5))        # -> 20 rows in fold 1, folds 2-5 empty
   y2 <- rep(rnorm(5), each = 4); ids2 <- rep(paste0("s", 1:5), each = 4)
   table(make_cv_folds(ids2, y2, 5))      # -> 20 rows in fold 1 (grouped case too)
   ```

   Consequence if applied as-is: in `group_aware_svm_cv()` the single filled
   fold has an empty training set, so all k folds hit the empty-fold guard and
   the whole CV estimate becomes `simpleError`/NA — the `svm_m_cv` artifact
   would be silently all-NA.

2. **`group_aware_svm_cv()` coerces y to a factor** (`dat_transform.R:166`:
   `y = factor(tr_i$y, levels = levels(y))`) — a regression CV would train k
   SVR *classifiers* over the factor levels of the continuous response.

3. **The metric is classification accuracy** (`dat_transform.R:173`:
   `accu[i] <- mean(pred == te_i$y)`) — ~0 for continuous y, and the artifact
   is labelled `model.type = "classification"` (`:186`).

Mitigating factor that makes the fix safe: **`svm_m_cv` has no consumers in
the regression pipeline.** Repo-wide grep shows the regression scripts only
`save()` it into the model RData (`reg_ml_svm.R:412`, `reg_ml_svm_nofs.R:230`,
`cv_reg_ml_svm.R:330`, `cv_reg_ml_svm_nofs.R:195`); no ROC/perf display reads
it, and the prediction scripts (`pred_dat_process*`) use only `svm_m` +
`dat_transform_param`. So the regression branch of the helper must produce a
structurally valid `rbiosvm_cv`-shaped object with a *meaningful* metric
(RMSE); no downstream contract constrains the field semantics.

### 1.3 Package side is ready (verified against the installed RBioFS)

`RBioFS::rbioClass_svm_ncv_fs_v3` (installed package, R 4.6):

- Signature includes `sampleIds = NULL`, `stratify = TRUE`, `center.scale = TRUE`,
  **`zscore = TRUE, minmax = FALSE`** (defaults — the flags must always be
  passed explicitly, as `cv_ml_svm.R:168-169` does).
- `model_type` is auto-detected: `is.factor(y)` -> classification, else
  regression. `uni.contrast` is required **only** for classification +
  `univariate.fs` — regression in-fold screening uses a `splines::ns(y)`
  design matrix (no contrast argument needed).
- Regression + `sampleIds`: outer folds come from the internal
  `.assign_group_folds_simple()` (verified to exist and work: each unique
  sampleid assigned to exactly one fold, folds balanced by group-mean y —
  the correct analogue of class stratification for continuous y).
- Regression without `sampleIds`: shuffled row-level folds.
- Per-fold transform: `center.scale = TRUE` triggers `zcore_minmax` on the
  fold's training rows only, applied to the fold's test rows — the same
  per-fold, leak-free semantics the classification CV-only path relies on.
- Per-fold regression output: `nested.cv.rmse` / `nested.cv.rsq`.

### 1.4 Latent bugs found inside the target code blocks (must-fix companions)

1. **`cv_reg_ml_svm.R:220`: `n_cores = CORE`** — undefined variable (the
   config/flag variable is `CORES`). Lazy evaluation means the crash appears
   only if `rbioClass_svm` evaluates the arg during final-model tuning of a
   CV-only regression run. Same bug family as the `dat_config_file` typo fixed
   in the 1130 session. Must fix (it sits in the very block being verified).
2. **Missing F5 error-path guard** (fixed in the classification twins
   `ml_svm.R:238-241`, `cv_ml_svm.R:146,193-196` but absent in all four
   regression scripts): neither `error_flag <- NA` initialization nor an
   `if (!is.na(error_flag)) { cat(error_flag); quit() }` before the
   `svm_nested_cv_fs$selected.features` extraction (`reg_ml_svm.R:197`,
   `cv_reg_ml_svm.R:169`). A nested-CV failure today crashes with the
   confusing "object 'svm_nested_cv_fs' not found" instead of the designed
   `fs_failure` path. This guard is part of the classification pattern being
   ported — include it.
3. **`n_core = CORES` (singular)** at `reg_ml_svm.R:250` and
   `reg_ml_svm_nofs.R:171`: `RBioFS::rbioClass_svm`'s formal is `n_cores`
   (verified from the signature), so the singular form is absorbed into `...`
   and silently ignored (final-model tuning falls back to single core).
   Silent, not a crash — fix as a secondary companion (one token each, in
   files already being edited).

### 1.5 Validation gap

`data/leakage_canary/` covers the two classification pipelines only (1130
residual: "no regression canary exists"). The fix cannot be verified as
leak-free without a regression group-leak canary; the plan adds one
(section 2, step 0; generator code in section 3).

### 1.6 Config check

`scripts/config_init_reg.sh:59`: `log2_trans=FALSE` by default, so the
in-fold univariate screen's `log2(x + 2)` path does not trip on the canary's
negative-valued noise features. No config change needed.

## 2. Implementation plan (overview)

Ordered steps (full spec with exact code in section 3):

| Step | File(s) | Change |
|---|---|---|
| 0 | `data/leakage_canary/make_canaries.R` | Add `canary_reg_group.csv` (regression group-leak canary, 40 subjects x 4 rows, 16-bit subject fingerprint, continuous subject-level y, 66 features total so the in-fold univariate screen is reliable). |
| 1 | `R_files/dat_transform.R` | Regression branches: `make_cv_folds()` (balanced random folds, no y-stratification; row-level for unique IDs, group-level for repeated IDs) and `group_aware_svm_cv()` (no factor coercion; per-fold RMSE; `model.type`/`metric` fields). Classification path untouched. |
| 2 | `R_files/reg_ml_svm.R` | Keep `training_raw`; nested CV -> `rbioClass_svm_ncv_fs_v3` + `sampleIds = training$sampleid` (center.scale stays `SVM_CV_CENTRE_SCALE`, mirroring `ml_svm.R`); `svm_m_cv` -> `group_aware_svm_cv` on raw training data; F5 guard; `n_core`->`n_cores`. |
| 3 | `R_files/reg_ml_svm_nofs.R` | Keep `training_raw`; `svm_m_cv` -> `group_aware_svm_cv(dfm = training_raw, ...)`; `n_core`->`n_cores`. |
| 4 | `R_files/cv_reg_ml_svm.R` | Keep `ml_dfm_raw`; **move the whole-dataset transform from before the nested CV to after it** (right before final-model fit; `dat_transform_param` stays a whole-set fit); nested CV -> `_v3` + `sampleIds` + `center.scale = isTRUE(tr$minmax) \|\| isTRUE(tr$zscore)` + explicit `zscore`/`minmax`; `svm_m_cv` -> `group_aware_svm_cv` on raw data; F5 guard; **`CORE` -> `CORES`**. |
| 5 | `R_files/cv_reg_ml_svm_nofs.R` | Keep `ml_dfm_raw` (transform block stays where it is — no nested CV in this variant, mirroring `cv_ml_svm_nofs.R`); `svm_m_cv` -> `group_aware_svm_cv(dfm = ml_dfm_raw, ...)`. |
| 6 | docs + canary suite | `data/leakage_canary/run_canaries.sh`: add regression entries (RG1 cv-only `-l`, RG2 cv-only `-u`, RG3 regular). `AGENTS.md`: update the regression residual bullet (group-awareness no longer pending). `README.md`: changelog entry. |

Design decisions (with rationale):

- **Mirror the classification reference implementations exactly** (`ml_svm.R`,
  `ml_svm_nofs.R`, `cv_ml_svm.R`, `cv_ml_svm_nofs.R`): same variable names
  (`training_raw` / `ml_dfm_raw` / `feat_sel_cv`), same call shapes, same
  comments. Consistency across the four+four scripts is the repo's established
  invariant.
- **Regular mode keeps passing the repo-transformed training set to the nested
  CV** (transform was fit on training rows only — not a leak); only
  `sampleIds` + the `_v3` variant change. The package's `center.scale`
  per-fold centering stays gated by `SVM_CV_CENTRE_SCALE` as in
  `ml_svm.R:213`.
- **CV-only mode feeds the nested CV RAW data** with the per-fold transform
  driven by the transform flags (`center.scale = isTRUE(tr$minmax) ||
  isTRUE(tr$zscore)` + explicit `zscore`/`minmax`), exactly as
  `cv_ml_svm.R:161-182`. The whole-dataset transform moves after the nested CV
  (it feeds only the final model and `dat_transform_param`, whose
  whole-set-fit semantics are unchanged — prediction artifacts unaffected).
- **Regression folds in `make_cv_folds`: balanced random, no stratification**
  (y-quantile stratification is a possible refinement, deferred: the
  classification unique-ID path is also just a shuffled legacy assignment, and
  `_v3`'s internal group-fold helper already balances by group-mean y for the
  nested CV).
- **`svm_m_cv` field semantics for regression:** keep the field names
  (`accuracy`, `tot.accuracy.summary`, `cv.models`) for structural
  compatibility; their values become per-fold RMSE / its mean-sd-sem. Add
  `model.type = "regression"` and `metric = "rmse"`. No consumer exists
  (1.2), so nothing else changes.
- **Shell scripts and config need no changes** (the R files are shared by both
  regression entry points; no new variables are introduced).

## 3. Detailed implementation prompt

The block below is a self-contained instruction for the implementing session.
It assumes no prior context beyond the repo's AGENTS.md.

---

```
TASK: Make the regression SVM pipelines leakage-proof and group-aware for
nested CV and the final-CV estimate, mirroring the 2026-11-28 classification
audit. Full assessment and evidence:
docs/sessions/session-20261206-reg_nested_cv_group_awareness_plan.md (read it first;
this prompt is the executable part).

WHY: reg_ml_svm.R / cv_reg_ml_svm.R run the base rbioClass_svm_ncv_fs
(row-level outer folds, no sampleIds) and all four regression scripts compute
svm_m_cv with rbioClass_svm_cv on pre-transformed data; cv_reg_ml_svm.R /
cv_reg_ml_svm_nofs.R apply the whole-dataset transform BEFORE the nested CV.
group_aware_svm_cv()/make_cv_folds() in R_files/dat_transform.R are
classification-only today and MUST be extended for continuous y first (see
step 1) — do not call them from the regression scripts before step 1 is done.
RBioFS::rbioClass_svm_ncv_fs_v3 is verified regression-capable (auto-detects
model_type from is.factor(y); regression + sampleIds uses group folds balanced
by group-mean y; uni.contrast only needed for classification).

Work from the repo root. Run every script with absolute pre-created -o dirs
(residual R3: relative -o breaks the ML steps). R 4.6 + installed RBioFS.

CONSTRAINTS
- Mirror the classification reference implementations 1:1 in structure,
  naming and comments: R_files/ml_svm.R, ml_svm_nofs.R, cv_ml_svm.R,
  cv_ml_svm_nofs.R.
- Classification behavior must NOT change: the edits to dat_transform.R add a
  regression branch gated on is.numeric(y); classification callers pass factor
  y and take the existing path. Verify with the classification canary suite
  (step 6, V7) — results must match the 2026-11-28 doc (G1 nested AUC ~0.6-0.75,
  U1 ~0.9, T1/T2 PASS).
- No changes to shell scripts, config files, prediction scripts, z_legacy/,
  or the PLSR validation scripts.
- Keep the tryCatch handlers' paste0(e) style; do not refactor unrelated code.

STEP 0 — regression canary (data/leakage_canary/make_canaries.R)
Append a fourth canary after canary_3 (reuse the existing set.seed(20261126)
lineage, fp matrix, n_subj = 40, rows_per_subj = 4):

    # 4. regression group-awareness canary (canary_reg_group.csv)
    # y is a continuous outcome that lives at the SUBJECT level: a per-subject
    # random effect (sd 1) plus small within-subject noise (sd 0.25). The
    # 16-bit fingerprint is a perfect subject identifier, so any row-level CV
    # fold (rows of the same subject on both sides) lets the model interpolate
    # fingerprint -> subject effect and collapse RMSE to the within-subject
    # noise level (~0.25); a group-aware fold (whole subjects held out) must
    # score the honest level ~ sqrt(1 + 0.25^2) ~ 1.03. 66 total features
    # (16 fp + F_sig + F_noise + 48 noise) keep the in-fold univariate screen
    # (quantile normalization) statistically reliable (see canary_uk notes).
    subj_effect <- rnorm(n_subj)
    canary4 <- do.call(rbind, lapply(seq_len(n_subj), function(i) {
      d <- data.frame(
        subjectid = sprintf("sub%02d", i),
        score = subj_effect[i] + rnorm(rows_per_subj, sd = 0.25),
        F_sig = rnorm(rows_per_subj),
        F_noise = rnorm(rows_per_subj)
      )
      for (j in seq_len(ncol(fp))) d[[colnames(fp)[j]]] <- fp[i, j]
      d
    }))
    nz4 <- matrix(rnorm(nrow(canary4) * 48), ncol = 48)
    colnames(nz4) <- paste0("F_nz", sprintf("%02d", 1:48))
    canary4 <- cbind(canary4, nz4)
    write.csv(canary4, file.path(out_dir, "canary_reg_group.csv"), row.names = FALSE)

Regenerate: Rscript data/leakage_canary/make_canaries.R

STEP 1 — regression branches in R_files/dat_transform.R
1a. make_cv_folds(): insert at the top of the function body, before
`y <- factor(y)`:

    # Continuous (regression) y: class stratification is not defined for a
    # continuous response, so use balanced random folds: row-level for unique
    # sampleids, group-level (every unique sampleid in exactly one fold) for
    # repeated sampleids. Classification callers pass factor y and fall
    # through to the stratified path below.
    if (is.numeric(y)) {
      if (length(unique(sampleids)) == length(sampleids)) {
        return(sample(rep_len(1:k, length(sampleids))))
      }
      g <- unique(sampleids)
      return(sample(rep_len(1:k, length(g)))[match(sampleids, g)])
    }

1b. group_aware_svm_cv():
  - after `y <- droplevels(dfm$y)`, add:  is_reg <- is.numeric(y)
  - in the per-fold model fit, replace
      y = factor(tr_i$y, levels = levels(y)),
    with
      y = if (is_reg) tr_i$y else factor(tr_i$y, levels = levels(y)),
  - replace `accu[i] <- mean(pred == te_i$y)` with
      if (is_reg) {
        # continuous y: per-fold RMSE (the 'accuracy' fields hold RMSE for
        # regression; no in-repo consumer relies on the classification meaning)
        accu[i] <- sqrt(mean((pred - te_i$y)^2))
      } else {
        accu[i] <- mean(pred == te_i$y)
      }
  - in the final `out <- list(...)`, replace
      model.type = "classification",
    with
      model.type = if (is_reg) "regression" else "classification",
      metric = if (is_reg) "rmse" else "accuracy",
  - update the function header comment: it now supports classification (factor
    y) and regression (numeric y; per-fold RMSE in the 'accuracy' fields).
  Do NOT change field names (accuracy / tot.accuracy.summary / cv.models) or
  the empty-fold error handling.

STEP 2 — R_files/reg_ml_svm.R (regular mode; used by train_reg.sh and
connectivity_ml_reg.sh without -x)
2a. Before the transform section (i.e. right after the train/test split block
that ends at the line `}` before the `# ------ leak-free data transformation`
comment, around line 142), add — mirror ml_svm.R:174:
    training_raw <- training # raw (untransformed) copy, kept for the group-aware CV estimate below
2b. Nested CV call (~line 170): change `rbioClass_svm_ncv_fs(` to
`rbioClass_svm_ncv_fs_v3(` and add `sampleIds = training$sampleid,` on the line
after `y = training$y,`. Keep `center.scale = SVM_CV_CENTRE_SCALE` and do NOT
pass zscore/minmax (the data is already repo-transformed on training rows only;
the package per-fold centering stays config-gated, exactly as ml_svm.R:206-226
does). Add the same explanatory comment ml_svm.R has above its call
(group-aware outer folds via sampleIds). Do NOT pass uni.contrast (regression).
2c. F5 guard: add `error_flag <- NA` before the `sink(...)` that opens the
nested-CV section; after the tryCatch block and BEFORE
`svm_rf_selected_features <- svm_nested_cv_fs$selected.features`, add (inside
the open sink, mirroring cv_ml_svm.R:190-196):
    # output to the shell script BEFORE extracting from svm_nested_cv_fs, which
    # does not exist when the step failed
    if (!is.na(error_flag)) {
      cat(error_flag)
      quit()
    }
2d. Replace the `svm_m_cv <- rbioClass_svm_cv(...)` block (lines 255-262) with
the classification twin's pattern (ml_svm.R:318-331), adapted to this file's
bare variables:
    sink(file = paste0(MAT_FILE_NO_EXT, "_svm_results.txt"), append = TRUE)
    cat("\n\n------ CV modelling ------\n")
    feat_sel_cv <- setdiff(svm_rf_selected_features, c("y", "sampleid"))
    svm_m_cv <- group_aware_svm_cv(
      dfm = training_raw[, c("y", "sampleid", feat_sel_cv), drop = FALSE],
      k = SVM_CROSS_K, minmax = tr$minmax, zscore = tr$zscore,
      kernel = SVM_CV_KERNEL,
      tune.method = SVM_CV_TUNE_METHOD, tune.cross.k = SVM_TUNE_CROSS_K,
      tune.boot.n = SVM_TUNE_BOOT_N,
      parallelComputing = PSETTING, n_cores = CORES,
      clusterType = CPU_CLUSTER,
      verbose = TRUE
    )
    sink()
    (The single-feature branch sets svm_rf_selected_features to all
    non-"y" columns including "sampleid"; the setdiff above strips it, so the
    column selection stays valid in both branches.)
2e. Secondary: line 250 `n_core = CORES` -> `n_cores = CORES` (the formal in
RBioFS::rbioClass_svm is n_cores; the singular form is silently ignored).

STEP 3 — R_files/reg_ml_svm_nofs.R (regular mode, -l)
3a. Same `training_raw <- training` addition as 2a (after the split block,
before the transform section, ~line 142).
3b. Replace the `svm_m_cv <- rbioClass_svm_cv(...)` block (lines 176-183) with
the step-2d block but with `dfm = training_raw,` (no feature selection in
nofs mode — mirror ml_svm_nofs.R:225 which passes the whole training_raw).
3c. Secondary: line 171 `n_core = CORES` -> `n_cores = CORES`.

STEP 4 — R_files/cv_reg_ml_svm.R (CV-only mode, -x)
4a. Replace the top transform block (lines 118-128) with the cv_ml_svm.R:134-143
pattern: keep `tr <- load_dat_process_config(RES_OUT_DIR, MAT_FILE_NO_EXT)`,
replace the `if (isTRUE(tr$minmax) || isTRUE(tr$zscore)) { ... fit ... }` block
with the comment (nested CV receives RAW data; whole-dataset transform applied
right before final-model fitting; dat_transform_param = whole-set fit for
prediction) plus:
    ml_dfm_raw <- ml_dfm # raw copy kept for the group-aware final CV estimate
4b. F5 guard: add `error_flag <- NA` before the nested-CV sink; add the
2c `if (!is.na(error_flag)) ... quit()` block before the extraction.
4c. Nested CV call (~line 142): `rbioClass_svm_ncv_fs(` ->
`rbioClass_svm_ncv_fs_v3(`; add `sampleIds = ml_dfm$sampleid,` after
`y = nested_cv_y,`; replace `center.scale = SVM_CV_CENTRE_SCALE,` with
`center.scale = isTRUE(tr$minmax) || isTRUE(tr$zscore),` and add
`zscore = isTRUE(tr$zscore), minmax = isTRUE(tr$minmax),` on the next line
(package fits the transform per outer fold on the fold's training rows only —
the flags must be explicit because the package defaults are zscore=TRUE,
minmax=FALSE). Mirror cv_ml_svm.R:158-182 (without uni.contrast: regression).
4d. Insert the whole-dataset transform for the final model between the SFS-plot
sink close and the `# ------ SVM modelling ------` section (~line 205),
mirroring cv_ml_svm.R:244-253 verbatim (adapt variable names):
    # ------ whole-dataset transform for the final model (CV-only mode) ------
    # In CV-only mode the whole dataset is the training set of the final model, so
    # fitting the transform on all data here is not a leak for the final artifact
    # (the reported nested-CV numbers above used per-fold transforms instead).
    if (isTRUE(tr$minmax) || isTRUE(tr$zscore)) {
      feat_all <- setdiff(names(ml_dfm), c("sampleid", "y"))
      res_g <- fit_dat_transform(ml_dfm[, feat_all, drop = FALSE], minmax = tr$minmax, zscore = tr$zscore)
      ml_dfm[, feat_all] <- res_g$transformed
      dat_transform_param <- res_g$param
    }
    Note: rffs_selected_dfm (built during the nested-CV section) and the _dl.csv
    export now carry RAW selected-feature values in CV-only mode — same
    behavior as the classification CV-only scripts.
4e. MUST FIX (latent bug): line 220 `n_cores = CORE` -> `n_cores = CORES`.
4f. Replace the `svm_m_cv <- rbioClass_svm_cv(...)` block (lines 225-232) with
the step-2d block but with `dfm = ml_dfm_raw[, c("y", "sampleid", feat_sel_cv), drop = FALSE],`
(mirror cv_ml_svm.R:274-291).

STEP 5 — R_files/cv_reg_ml_svm_nofs.R (CV-only mode, -x -l)
5a. In the top transform section (lines 118-128): keep the transform block in
place (no nested CV in this variant, so its position only feeds the final
model — mirror cv_ml_svm_nofs.R:134-150), add `ml_dfm_raw <- ml_dfm` right
after `tr <- load_dat_process_config(RES_OUT_DIR, MAT_FILE_NO_EXT)`, and
update the section comment to match cv_ml_svm_nofs.R:134-139 (whole-dataset
transform = final model's training set; final CV estimate uses RAW data with
per-fold transforms).
5b. Replace the `svm_m_cv <- rbioClass_svm_cv(...)` block (lines 145-152) with
the step-2d block but with `dfm = ml_dfm_raw,` (mirror cv_ml_svm_nofs.R:177-186).

STEP 6 — canary suite + docs
6a. data/leakage_canary/run_canaries.sh: add three regression entries mirroring
the G1 entry structure but driving train_reg.sh on
data/leakage_canary/canary_data/canary_reg_group.csv (-s subjectid -y score):
RG1: `-l -x` (CV-only nofs), RG2: `-u -x` (CV-only, in-fold univariate),
RG3: plain (regular mode). Print the per-fold / mean final-CV RMSE lines from
OUTPUT/<base>_svm_results.txt and the "Group-aware CV folds:" line.
6b. AGENTS.md: update the "Known residual leakage" paragraph: the regression
SVM path is now fully leakage-proof AND group-aware (nested CV via
rbioClass_svm_ncv_fs_v3 + sampleIds; svm_m_cv via group_aware_svm_cv on raw
data with per-fold transform fit, regression-aware). Remove "group-awareness
pending". Keep the other residuals (PLS-DA R1, conn CVUNI=FALSE slowness,
numeric-y validation) intact.
6c. README.md: new changelog entry for this change (mirror the
0.5.x-20261130 entry style): what changed, why (leak + group-awareness),
behavior note (regression CV estimates are now honest; previously inflated for
repeated-sampleid data; svm_m_cv accuracy fields hold per-fold RMSE in
regression mode).

VERIFICATION (run ALL; T = a scratch dir under
/private/var/folders/h0/y9lck4c90jzgw8k3xs0h6zlc0000gn/T/opencode/regcv/)
V0. Helper unit check (expect balanced folds, e.g. ~4/fold; no group split):
    Rscript -e 'source("R_files/dat_transform.R"); set.seed(1);
      y <- rnorm(20); ids <- paste0("s",1:20); print(table(make_cv_folds(ids, y, 5)));
      y2 <- rep(rnorm(5), each=4); ids2 <- rep(paste0("s",1:5), each=4);
      f2 <- make_cv_folds(ids2, y2, 5);
      print(table(factor(f2, levels=1:5)[match(ids2, unique(ids2))]))'
    (pre-fix this returns 20 in fold 1 — that is the bug being fixed)
V1. OLD-path evidence (pre-fix code, run BEFORE committing step 2-5 changes, or
on a git stash): direct call of the base variant on the canary:
    Rscript -e 'library(RBioFS); d <- read.csv("data/leakage_canary/canary_data/canary_reg_group.csv");
      set.seed(1); out <- rbioClass_svm_ncv_fs(x = d[, !colnames(d) %in% c("subjectid","score")],
      y = d$score, center.scale = TRUE, univariate.fs = FALSE, kernel = "radial",
      cross.k = 10, tune.method = "cross", tune.cross.k = 10, parallelComputing = FALSE,
      verbose = TRUE)'
    Expect nested-CV RMSE well below ~0.5 (near the within-subject noise sd
    0.25) — the row-level leak. Record the number.
V2. NEW cv-only nofs:  bash train_reg.sh -i data/leakage_canary/canary_data/canary_reg_group.csv -s subjectid -y score -l -x -o $T/rg1
    Expect: exit 0; results file contains "Group-aware CV folds: ON
    (sampleid-level)"; final CV mean RMSE ~1.0 (honest level sqrt(1+0.0625)),
    i.e. an order-of-magnitude gap vs V1. Model RData exists with
    dat_transform_param (whole-dataset fit).
V3. NEW cv-only -u:  same command with -u instead of -l.
    Expect: exit 0; all 10 nested-CV folds complete; per-fold nested RMSE at
    the honest level (NOT ~0.25). The in-fold univariate screen is expected to
    select the fingerprint bits (they are the strongest within-fold
    predictors) — that is fine: whole subjects are held out, so the estimate
    stays honest. If a fold fails the screen, raise uni.alpha in a scratch
    config (do NOT weaken the canary).
V4. NEW regular mode:  same command without -x.
    Expect: exit 0; nested CV on the training side with group-aware folds;
    final CV mean RMSE ~1.0; dat_transform_param = TRAINING-ONLY fit
    (unchanged semantics).
V5. Transform artifact (cv-only semantics unchanged): load
    $T/rg1/OUTPUT/canary_reg_group_final_svr_model.Rdata, compare the
    persisted dat_transform_param fmin/fmax of any feature against the
    WHOLE-dataset min/max from the canary csv — must match exactly. (In V4 the
    same check must match the training-set-only min/max; a one-liner
    comparison of ml_training.csv suffices.)
V6. Real-data smoke (known-green recipe from the 1130 session, R7b):
    regenerate the ordinal-encoded effort response in a scratch csv from
    data/2_tabular/working_el_rev2_effort.csv (effort none/low/medium/high ->
    0/1/2/3), then run train_reg.sh regular and -x modes with it.
    Expect: exit 0 both modes, model RData with dat_transform_param, nested
    CV completes (unique sampleids in that dataset: row-level path, folds
    balanced).
V7. Classification regression gate (the dat_transform.R edit is SHARED):
    bash data/leakage_canary/run_canaries.sh
    Expect: results identical to the 2026-11-28 doc (G1 nested AUC ~0.619,
    final CV ~0.775; G2 no crash; T1 PASS training-only; T2 PASS whole-dataset;
    U1 nested AUC ~0.898, F_subj not selected).

COMPLETION CRITERIA
- V0-V7 all pass; the V1-vs-V2 RMSE gap is recorded in a new session doc
  docs/session_20261207_*.md (or the date used) with the numbers.
- No changes outside the file list in the plan; z_legacy/ untouched.
- No debug instrumentation left; R files parse (Rscript -e 'parse(file=...)').
- AGENTS.md + README updated.
```

## 4. Expected behavior changes (to state in the release notes)

1. **Regression CV estimates become honest.** For data with repeated
   sampleids, nested-CV and final-CV error metrics were previously inflated
   (rows of the same subject on both sides of a fold + transform/centering
   fitted outside the folds). After the fix they drop to the true generalization
   level. For data with unique sampleids there is no group leak, but the fold
   composition changes (different random folds / group-aware variant), so
   numbers still shift slightly between code versions. Users comparing old vs
   new run results must not read the difference as a model-quality change.
2. **`svm_m_cv` artifact in regression mode:** the `accuracy` /
   `tot.accuracy.summary` fields now hold per-fold **RMSE** (mean/sd/sem of
   RMSE); new fields `model.type = "regression"` and `metric = "rmse"`. No
   in-repo consumer (verified 2026-12-06); prediction is unaffected
   (uses `svm_m` + `dat_transform_param` only).
3. **CV-only regression artifacts:** `_dl.csv` export and the hcluster
   heatmaps now carry RAW selected-feature values (previously
   whole-dataset-transformed) — identical to the established classification
   CV-only behavior. `dat_transform_param` remains a whole-dataset fit, so
   prediction results are byte-identical to before.
4. **`dat_transform_param` semantics unchanged in all modes** (regular =
   training-only fit; CV-only = whole-set fit).

## 5. Risks and mitigations

| Risk | Likelihood | Mitigation |
|---|---|---|
| `_v3` regression + sampleIds branch is new to this repo (only classification has exercised `_v3`) | medium | V3 (cv-only `-u` canary run) is the gate; the package branch was read and the fold helper empirically tested this session |
| In-fold univariate screen on the regression canary behaves differently (limma on `ns(y)` design) | low | canary has 66 features (above the ~30-60 feature reliability floor, residual R5); `uni_fdr`/`uni.alpha` defaults unchanged; if a fold stops at the screen, raise `uni.alpha` in a scratch config |
| Shared-helper edit (step 1) silently changes classification folds/metrics | low | branch is gated on `is.numeric(y)`; classification passes factor y; V7 re-runs the full classification canary suite and must match 1128 numbers |
| `cv_reg_ml_svm.R` transform move changes the persisted `dat_transform_param` | none (by design) | still a whole-dataset fit (4d uses all rows of `ml_dfm`); V5 checks byte equality of the params against whole-set statistics |
| `CORE` -> `CORES` fix (4e) changes which cores final-model tuning uses in CV-only mode | n/a | restores the intended value; the previous code was undefined-variable, i.e. a latent crash, not a working alternative |
| Single-feature edge (`input_n_total_features == 1`) in the new `svm_m_cv` calls | low | `setdiff(svm_rf_selected_features, c("y","sampleid"))` strips the sampleid carried by that branch's feature list, so the column selection resolves to y + sampleid + the single feature in both reg files |

## 6. Out of scope (residuals remain as documented)

- CV-only PLS-DA validation package-side leak (R1, `cv_plsda_val_svm.R` /
  `cv_reg_plsr_val_svm.R`) — needs an RBioFS package change.
- `CVUNI=FALSE` conn baseline slowness (15+ min; nofs conn 8h+) — separate
  performance issue.
- Early numeric-y validation recommendation (1130 doc, Residuals) — separate
  small feature; not required by this fix.
- `data/test_util.sh` and `data/docs/*.html` stale `-k`/`_w_prior.csv`
  wording — cosmetic, pre-existing.
- The `n_core`/`n_cores` singular form is fixed in the two files being
  edited; if the same typo exists elsewhere it is out of scope.
