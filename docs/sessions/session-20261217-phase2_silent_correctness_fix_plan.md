# Session 2026-12-17 — Phase 2 detailed execution plan: silent-correctness fixes in training

## Metadata

- **Date:** 2026-12-17
- **Input:** `docs/sessions/session-20261215-classification_bug_fix_roadmap.md` (Phase 2) + `docs/sessions/session-20261215-classification_bug_assessment.md` (findings M-F1, M-F2, R-M16, B-N3, B-N5, B-N6, B-N11, R-H4, R-H5, R-M3, R-M4/M-F8, S-M9).
- **Nature:** detailed execution plan + implementation prompt (handoff). Phase 2 goal per the roadmap: every number the results files report is computed the way the repo's contract claims.
- **Precondition check (2026-12-17):** Phase 1 is merged (`7efb90c`..`07f5f67`). All line anchors below were re-verified against the current tree at commit `07f5f67`; they have shifted from the assessment's 2026-12-15 numbers. If the tree has moved again, re-locate anchors before editing.

## 1. Assessment of the Phase 2 roadmap

The roadmap's Phase 2 structure (batches 2a–2g, file-centric, canary-gated) is sound. Re-verification on 2026-12-17 confirms every Phase 2 target is still present post-Phase 1, and settles the verification questions the roadmap deferred to fix time.

### 1.1 Confirmed still present (direct read at `07f5f67`)

- **2a (M-F1):** all four final-model `rbioClass_svm()` calls omit `sampleIds`: `ml_svm.R:305-314`, `ml_svm_nofs.R:213-222`, `cv_ml_svm.R:280-288`, `cv_ml_svm_nofs.R:168-176`.
- **2b (M-F2, R-M16):** `ml_svm.R:211-231` feeds the **already-transformed** `training` matrix (transformed at :181-183) to `rbioClass_svm_ncv_fs_v3` with `center.scale = CONFIG_LIST$SVM_CV_CENTRE_SCALE` and no `zscore=`/`minmax=` args. The correct mirror pattern (`cv_ml_svm.R` ~:156-176: raw data + explicit flags + `sampleIds`) is intact.
- **2c (S-M9):** `fs_failure` sentinel is cat'ed **inside the active sink** in both FS scripts: `ml_svm.R` sink opens :195, sentinel `cat(ERROR_FLAG); quit()` at :243-246, sink closes :252; `cv_ml_svm.R` sink opens :152, sentinel at :205-208, sink closes :214. The shell `case` branches are dead.
- **2d:** `ml_svm_nofs.R:315` `out[j] <- NA` (local, R-H4); `ml_svm_nofs.R:246` bare `SVM_PERM_METHOD` (B-N3, crash); nofs ROC blocks unguarded (R-M3, `ml_svm_nofs.R:277` onward); save lists at `ml_svm_nofs.R:421` and `cv_ml_svm_nofs.R:342` reference objects that a caught error can leave undefined (R-M4/M-F8).
- **2e (M-F3, B-N6):** all six positional `svm.roc_object[[i]]` extraction sites confirmed: `ml_svm.R:396,470`; `ml_svm_nofs.R:311`; `cv_ml_svm.R:368,439`; `cv_ml_svm_nofs.R:257`. `mean/sd` without `na.rm` at `ml_svm.R:419`, `cv_ml_svm.R:390,472`, `ml_svm_nofs.R:340-341`, `cv_ml_svm_nofs.R:286-287`. `dat_transform.R:184` forces full-dataset levels onto every fold's training rows.
- **2f (R-H5):** `ml_svm.R:199` and `cv_ml_svm.R:156` still build the single-feature `svm_rf_selected_features` with `%in% "y"` only, keeping `sampleid`. (The nofs writers were already fixed in Phase 1: `ml_svm_nofs.R:141`, `cv_ml_svm_nofs.R:140`.)
- **2g (B-N11):** `if (CONFIG_LIST$RANDOM_STATE)` falsy-zero bug at `ml_svm.R:118-120`, `ml_svm_nofs.R:119-121`, `cv_ml_svm.R:118-120`, `cv_ml_svm_nofs.R:119-121`.

### 1.2 Package facts verified today (RBioFS 0.8.4.20261213, installed)

These settle the roadmap's two deferred verification items:

1. **`rbioClass_svm` has formals `sampleIds`, `zscore`, `minmax`, `stratify`** (checked via `formals()`); its body validates `sampleIds` length against `nrow(x)` and uses them for group-aware inner tuning CV. → The 2a fix is a pure repo-side change; 2b's `zscore=`/`minmax=` args exist on `rbioClass_svm_ncv_fs_v3` too (formals verified).
2. **B-N5 is NOT fixed for free.** `rbioClass_svm_perm` has **no** `sampleIds` formal, and its permuted-refit calls to `rbioClass_svm(...)` (body lines ~37-79) do not pass `sampleIds`. Assessment §9.5's "fixed for free once M-F1 lands" is **false for the installed version**. Consequences and handling: §3.3 below.
3. **M-F2's log2 sub-claim is resolved (was suspicion):** the installed `rbioClass_svm_ncv_fs` family applies `log2(x + 2)` to screening input and already hard-stops with a descriptive error on non-finite results ("input values below -2 are invalid for log2(x + 2) ... rerun with uni.log2trans = FALSE"). So on the documented-valid config `zscore_standardization=TRUE` + `-u` + `log2_trans=TRUE`, regular mode currently dies into `fs_failure` **by package design**; feeding raw data (the 2b fix) removes the trigger because in-fold screening on raw data is the package's intended input. The sub-claim needs no separate repro.

### 1.3 New finding recorded during this assessment (addendum to the assessment per roadmap rule)

- **N-P2-1 (Medium, confirmed by direct read) — `train_class.sh:219` guards the whole sentinel `case` with `if [ $LFLAG -eq 1 ]`**, so the `conflicting_sampleid` check never runs in nofs mode, even though `ml_svm_nofs.R:150-152` and `cv_ml_svm_nofs.R` emit that sentinel. Additionally `connectivity_ml.sh:243-254` checks `fs_failure` with no `LFLAG` guard and has no `conflicting_sampleid` branch at all (overlaps S-L7, assigned to Phase 6 there; the guard-correctness slice is pulled into 2c because 2c's stated job is "verify the `case` branches go live"). Correct end state: `conflicting_sampleid` is checked in **all** modes; `fs_failure` only when an FS script actually runs (regular/CV-only × FS/nofs → `fs_failure` is only reachable from `ml_svm.R`/`cv_ml_svm.R`, i.e. `LFLAG=1`).

## 2. Decisions locked by this plan (roadmap left these open)

| # | Question | Decision | Rationale |
|---|---|---|---|
| D1 | 2c sentinel channel | Sentinel emitted as a **dedicated line on stdout, after `sink()` closes**; shell switches from exact-match `case` to **line-grep** (`grep -qx`) over the captured `rscript_display`; `quit()` stays (exit 0 is fine once grep works). | `r_var` captures *all* of R's stdout through a `tee` pipeline (`train_class.sh:184-212`), so exact-string `case` can never match once any other stdout output exists (e.g. `svm_m_perm` auto-print at `ml_svm_nofs.R:273`). Exit status is unusable (pipeline status is `tee`'s). Grep is the minimal robust channel, and the sentinel stays out of the results txt. |
| D2 | 2a `sampleIds` for the CV-only final fit | Pass `sampleIds = ml_dfm$sampleid` (full-data fit: all data is its training set). Row alignment: pass the vector in `ml_dfm` row order; if `final_svm_data`/`svm_training` was subset, subset the id vector identically. | Package validates `length(sampleIds) == nrow(x)` and errors otherwise, so misalignment fails loudly, not silently. |
| D3 | 2a `tune.method="boot"` | No code path change. When `has_repeated_sampleid` is TRUE and `tune.method != "cross"`, `cat` a one-line warning into the results file (inside the existing sink) that bootstrap tuning cannot be group-aware. | Package only supports group-aware inner CV for `"cross"`; a warning converts silent optimism into documented caveat. |
| D4 | B-N5 (perm not group-aware) | **No in-repo workaround.** When `has_repeated_sampleid`, cat a warning into the results file before `rbioClass_svm_perm` stating that the permuted refits are row-level (package limitation, RBioFS 0.8.4.20261213) and the p-value is not group-aware. Record a package follow-up in §9 bookkeeping. | Roadmap rule: dependency-check failures get recorded, not hacked around. M-F1 still makes the *observed* statistic (`tot.accuracy`) group-aware; only the null distribution stays row-level. |
| D5 | 2b in-fold `center.scale` semantics | Mirror `cv_ml_svm.R` exactly: pass **raw** features + `zscore = tr$zscore`, `minmax = tr$minmax`, `center.scale = isTRUE(tr$minmax) \|\| isTRUE(tr$zscore)`. `SVM_CV_CENTRE_SCALE` becomes inert for the nested CV in regular mode, matching the CV-only twin's existing behavior. | Consistency between modes is the contract claim; the flag's only sane values are derived from the transform flags anyway. Record the inert-knob fact in session notes; full knob cleanup is Phase 5 (M-F5 family) if the maintainer wants it removed. |
| D6 | 2g `random_state=0` | **0 becomes a legal seed.** Seed whenever `!is.na(CONFIG_LIST$RANDOM_STATE)` (guard also covers the `as.numeric()` NA path, which currently errors with "missing value where TRUE/FALSE needed"). Update the template comment at `config_file_templates/config_template_for_classification:6` ("0 is FALSE...") to state 0 is a valid seed and NA/empty means unseeded. Default stays `1`, so default behavior is unchanged. | The roadmap's acceptance gate explicitly requires `random_state=0` → bit-identical repeated runs (GC5). `set.seed(0)` is legal in R. The template comment documented the bug as intent; the roadmap overrules it, and reproducibility-by-default is the safer contract. |
| D7 | 2e fold levels (B-N6) | In `group_aware_svm_cv`, stop forcing full-dataset levels on fold-training rows: `factor(tr_i$y)` (natural per-fold levels) instead of `factor(tr_i$y, levels = levels(y))`. Combined with name-based extraction (2e), a fold missing a class yields `NA` for that class instead of scrambled labels. | An empty-level class in a fold's training data is meaningless to the model; per-fold levels match what the package's ROC builder does anyway. Classification-only branch; regression branch untouched. |

## 3. Execution order and commit map

Ordering follows the roadmap's sequencing notes: **2c first** (so regressions in later batches surface as real sentinels), then the headline items **2a, 2b**, then **2d, 2e, 2f, 2g**. Canary-first per the cross-cutting plan: each batch's canary is demonstrated **red on pre-fix code** before the fix commit lands.

| Step | Batch | Findings | Files | Commit |
|---|---|---|---|---|
| 0 | Canary harness | — | `data/leakage_canary/make_canaries.R`, `run_canaries.sh`, new `canary_data/` entries | `test(canary): Phase 2 red-baseline entries` |
| 1 | 2c | S-M9, N-P2-1 (+S-L7 guard slice) | `ml_svm.R`, `cv_ml_svm.R`, `train_class.sh`, `connectivity_ml.sh` | `fix(sentinel): fs_failure/conflicting_sampleid reach the shell` |
| 2 | 2a | M-F1, B-N5 (warning only, D4) | 4× `*ml_svm*.R` | `fix(group): sampleIds into final-model fits` |
| 3 | 2b | M-F2, R-M16 | `ml_svm.R` | `fix(nested-cv): regular mode feeds raw data with explicit transform flags` |
| 4 | 2d | R-H4, R-M3, R-M4/M-F8, B-N3 | `ml_svm_nofs.R`, `cv_ml_svm_nofs.R` (+ shared save-list pre-inits in `ml_svm.R`, `cv_ml_svm.R`) | `fix(nofs): handler scoping, ROC guards, save safety, SVM_PERM_METHOD` |
| 5 | 2e | M-F3, B-N6 | 4× `*ml_svm*.R`, `dat_transform.R` | `fix(auc): name-based per-class extraction + per-fold levels` |
| 6 | 2f | R-H5 | `ml_svm.R`, `cv_ml_svm.R` | `fix(features): exclude sampleid from single-feature feature list` |
| 7 | 2g | B-N11 | 4× `*ml_svm*.R`, config template comment | `fix(seed): random_state=0 is a legal seed` |

One commit per batch; messages name the finding IDs. Do not push. Delegation (roadmap principle 6): the orchestrator may run steps 0-7 as sequential subagent invocations to keep context small; each subagent gets §8's prompt scoped to its step plus pointers to this document. A single implementer working the steps in order is equally valid.

## 4. Batch details (anchors at `07f5f67`; re-locate if the tree moved)

### 4.1 Step 0 — canary harness (red baseline first)

Extend `data/leakage_canary/` (designs in §5). Protocol per the cross-cutting plan: each new entry must **fail on the current (pre-fix) tree** and pass after its fix commit. Record the red-baseline output in the session addendum. Runtime budget: keep new datasets small (≤ 60 rows, ≤ 10 features, `svm_cross_k` small via per-entry configs) so the full suite stays practical.

### 4.2 Batch 2c — sentinel channel (S-M9, N-P2-1)

**R side** (pattern identical in both files):

- `ml_svm.R`: sink opens :195; error handler at :233-238 sets `ERROR_FLAG <<- "fs_failure\n"` (keep as-is, message stays in the results txt). The check block at :243-246 currently does `cat(ERROR_FLAG); quit()` **inside** the sink. Fix: close the sink first, then emit, e.g. `sink(); cat(ERROR_FLAG); quit()` — or move the whole check block to just after the `sink()` at :252, keeping it **before** the feature-extraction code at :249-250 (which must not run when the FS step failed). Preserve the existing comment about ordering.
- `cv_ml_svm.R`: same fix around :205-208 (sink opens :152, closes :214).
- `conflicting_sampleid` emitters exist only in the regular twins (`ml_svm.R:146-149`, `ml_svm_nofs.R:150-153`; the cv twins have no guard at all — that is R-M8, Phase 4/4d, do not add one here). They already cat before any sink — verify, no change expected.
- The `R-L10` warning-in-sink (`cv_ml_svm.R` ~:150) is Phase 6/6c; do not touch.

**Shell side:**

- `train_class.sh:218-238`: replace the `[ $LFLAG -eq 1 ]`-guarded exact-match `case` with unconditional line-grep checks:
  - `if printf '%s\n' "$rscript_display" | grep -qx "conflicting_sampleid"; then` → red error + `exit 1` (all modes).
  - `if [ $LFLAG -eq 1 ] && printf '%s\n' "$rscript_display" | grep -qx "fs_failure"; then` → red error (with the actionable "try a larger uni_alpha ..." hint) + `exit 1`.
- `connectivity_ml.sh:242-254`: same two checks (this also lands the S-L7 parity slice: the truncated "See" message and the missing `conflicting_sampleid` branch; the remaining S-L7 items stay in Phase 6).
- Remember: shell flag convention `0` = true (`LFLAG=1` means FS mode).

**Verify:** GC6 + GC7 (red before, green after); `bash -n` both shells; one real FS run and one nofs run to confirm normal stdout is unaffected.

### 4.3 Batch 2a — `sampleIds` into final-model fits (M-F1; B-N5 warning per D4)

Add `sampleIds = <id vector>` to the four final-model calls:

| File | Call site | Fit data | `sampleIds` expression |
|---|---|---|---|
| `ml_svm.R` | :305-314 | `svm_training` (train split) | `training_sampleid` (already defined at :302) |
| `ml_svm_nofs.R` | :213-222 | `svm_training` | `training$sampleid` (train split; confirm the local name at fix time) |
| `cv_ml_svm.R` | :280-288 | `final_svm_data` (whole dataset, no id column) | `ml_dfm$sampleid` (whole dataset, row-aligned) |
| `cv_ml_svm_nofs.R` | :168-176 | `final_svm_data` | `ml_dfm$sampleid` |

- The package validates `length(sampleIds) == nrow(x)` (verified), so any misalignment errors loudly. Do **not** pass `NULL` when ids are unique — always pass the column; group-awareness is a no-op when every id is unique.
- **B-N5 warning (D4):** before each `rbioClass_svm_perm(...)` call (`ml_svm.R:345`, `ml_svm_nofs.R:251`, cv twins), if repeated sampleids exist, `cat` one warning line into the results file (inside the surrounding sink is fine — it is a results-file caveat, not a shell sentinel): `WARNING: repeated sampleids detected; rbioClass_svm_perm refits are row-level (RBioFS limitation), the permutation p-value is not group-aware.`
- **D3 warning:** same placement; if `has_repeated_sampleid && tolower(CONFIG_LIST$SVM_CV_TUNE_METHOD) != "cross"`, warn that bootstrap tuning cannot be group-aware.
- `has_repeated_sampleid` is already computed in each script (`ml_svm.R:140`); reuse it.

**Verify:** GC1 (red before: row-level internal accuracy on the fingerprint dataset; green after: group-level). Existing G1/G2/U1/RG* stay green.

### 4.4 Batch 2b — regular-mode nested CV contract (M-F2, R-M16)

Restructure `ml_svm.R` so the nested CV receives **raw** data, mirroring `cv_ml_svm.R` ~:156-176:

- Current: `training` transformed at :181-183; nested CV at :211-231 consumes transformed `training` with `center.scale = CONFIG_LIST$SVM_CV_CENTRE_SCALE`, no `zscore=`/`minmax=`.
- Fix (D5): at the nested-CV call, use `training_raw` (kept at :179) for `x` and `sampleIds`; pass `zscore = tr$zscore`, `minmax = tr$minmax`, `center.scale = isTRUE(tr$minmax) || isTRUE(tr$zscore)`. Everything else (kernel, cross.k, tune args, fs args, `univariate.fs = CONFIG_LIST$CVUNI`, `uni.log2trans`, etc.) stays.
- Do **not** change: the transform of `training`/`test` for the final model (:181-184 stays), the `ml_dfm` visualization transform (:187-192 stays), `group_aware_svm_cv` input (`training_raw`, :326-327 stays), or the single-feature branch.
- Note the downstream effect to verify: `svm_nested_cv_fs$selected.features` may change (screening now on raw data — which is the contract). The `rffs_selected_dfm` subsetting at :250 and final-model feature subsetting are name-based, so they adapt automatically.
- Confirm the `cv_ml_svm.R` mirror pattern's exact argument names against `formals(rbioClass_svm_ncv_fs_v3)` at fix time (already verified: `zscore`, `minmax`, `sampleIds` all exist).

**Verify:** GC2 (red before: `zscore + log2 + -u` regular run dies with `fs_failure`; green after: completes, and nested-CV AUC on `canary_group.csv` stays at honest level). G1-style regular-mode FS runs stay green.

### 4.5 Batch 2d — nofs handler scoping, ROC guards, save safety, B-N3 (R-H4, R-M3, R-M4/M-F8, B-N3)

`ml_svm_nofs.R` + `cv_ml_svm_nofs.R` (one read, one commit; shared save-fragility pattern also touched in the FS twins):

1. **B-N3 (one-token fix, High):** `ml_svm_nofs.R:246` bare `SVM_PERM_METHOD` → `CONFIG_LIST$SVM_PERM_METHOD`. Crash fires only in `-l` mode with exactly one feature column (short-circuit `&&`), before perm and `save()`.
2. **R-H4:** `ml_svm_nofs.R:315` `out[j] <- NA` → `out[j] <<- NA`; same in `cv_ml_svm_nofs.R` (its loop ~:251-262; the FS twins already use `<<-`, e.g. `ml_svm.R:474`).
3. **`na.rm`:** add `na.rm = TRUE` to the `mean`/`sd` calls over `final_cv_auc` / `rffs_nested_cv_auc`: `ml_svm_nofs.R:340-341`, `cv_ml_svm_nofs.R:286-287`, `ml_svm.R:418-419`, `cv_ml_svm.R:389-390,471-472` (the only site that already has it is `ml_svm.R:502-503`).
4. **R-M3:** wrap each nofs ROC block (`ml_svm_nofs.R:277` sink-open through the `svm_m_test` ROC call; `cv_ml_svm_nofs.R` equivalent) in `tryCatch`, mirroring the FS twins' handler shape (`cat` the error message into the results txt; no sentinel — the model must still save).
5. **R-M4/M-F8 save safety:** pre-initialize every name in the `save()` lists before the guarded blocks: `final_cv_auc`, `svm_m_training_svm_roc_auc`, `svm_m_test_svm_roc_auc` (nofs save lists: `ml_svm_nofs.R:421`, `cv_ml_svm_nofs.R:342`), and in the FS twins confirm `rffs_nested_cv_auc` / `final_cv_auc` / both roc_auc objects are initialized on **all** paths, including when the first tryCatch (`ml_svm.R:~372-383`) or the single-feature branch fails (M-F8 extension from assessment §9.1). Use `NA` scalars as the FS twins already do (`ml_svm.R:204-207,439`).
6. Optional cosmetic (same read, same commit): dead `cat` after `next` (`ml_svm.R:491`, `ml_svm_nofs.R:332`, and the cv-twin equivalents) — this is R-L2/6b, take it only if it does not grow the diff.

**Verify:** GC4 (red before: single-feature `-l` run dies with "object 'SVM_PERM_METHOD' not found"; green after: reaches `save()`). A `-l` run on `canary_group.csv` still produces a model whose `final_cv_auc` has no spurious 0.0 fold values.

### 4.6 Batch 2e — name-based per-class AUC extraction + fold levels (M-F3, B-N6)

**Repo extraction sites (all six):** `ml_svm.R:396` (nested) and `:470` (final CV); `ml_svm_nofs.R:311`; `cv_ml_svm.R:368,439`; `cv_ml_svm_nofs.R:257`. Current pattern: `out[j] <- roc_object[[i]]$auc` with `i` = position in full-data class order → scrambled labels when a fold's `svm.roc_object` was built over `droplevels()`-reduced levels.

**Fix pattern (apply identically at all six sites):**

```r
# name-based extraction: key on class names, not positions
fold_names <- names(fold$svm.roc_object)          # per-fold, may be reduced
out[j] <- if (cls %in% fold_names) fold$svm.roc_object[[cls]]$auc else NA_real_
```

- Class name universe: derive once from the full data (`levels(ml_dfm$y)` / `levels(y)` as available at each site), then extract per fold by name; missing class in a fold → `NA` (the existing NA-handling + `na.rm` reporting from 2d covers the summary stats, and `ml_svm.R:499-501` already prints a "missing iterations" WARNING).
- Keep the existing `final_cv_names` / `nested_cv_names` discovery loops (first-successful-fold naming) but validate: after name-based extraction, `names(final_cv_auc)` should equal the full class universe; if a fold supplied different names, `cat` a one-line note into the results file. Do not restructure the naming loops beyond that.
- The single-call paths (`rbioClass_svm_roc_auc`, `rbioClass_svm_cv_roc_auc`) are already name-based per assessment §4 — leave them.

**B-N6 (D7):** `dat_transform.R:184`: `factor(tr_i$y, levels = levels(y))` → `factor(tr_i$y)` in the classification branch of `group_aware_svm_cv` (regression branch untouched). This lets a fold whose training rows miss a class fit without an empty-level class; held-out predictions for the missing class come back unmatched and the name-based extractor records `NA` instead of scrambling.

**Verify:** GC3 (red before: positional scrambling on the unbalanced 3-class canary — the perfectly separable class shows AUC ≈ 1 under the *wrong* label; green after: labels correct). `dat_transform.R` change is canary-guarded by T1/T2/G1/G2/RG1-RG3 (must stay green — the levels change only affects folds with missing classes, which the existing canaries do not exercise; if any existing canary has repeated sampleids and small k, watch it closely).

### 4.7 Batch 2f — single-feature feature list (R-H5)

- `ml_svm.R:199` and `cv_ml_svm.R:156`: `!names(ml_dfm) %in% "y"` → `!names(ml_dfm) %in% c("sampleid", "y")` (match the nofs writers' Phase 1 wording).
- Audit internal consumers of the single-feature `svm_rf_selected_features` in both files before committing: `ml_svm.R:296-297` builds `svm_training`/`svm_test` by dropping `sampleid` directly (unaffected); `:325` `feat_sel_cv` already `setdiff`s `sampleid` (unaffected); `pred_classif.R:68` membership check is the beneficiary. Grep for other reads of `svm_rf_selected_features` in the single-feature path.

**Verify:** GC4's RData assertion (field excludes `sampleid`) + the Phase 1 smoke `run_predict_smoke.sh` single-feature prediction path (if a single-feature predict scenario exists there; otherwise add one line to GC4: train single-feature FS → `predict_class.sh` succeeds).

### 4.8 Batch 2g — seeding (B-N11, D6)

All four sites (`ml_svm.R:118-120`, `ml_svm_nofs.R:119-121`, `cv_ml_svm.R:118-120`, `cv_ml_svm_nofs.R:119-121`):

```r
# 0 is a legal seed; NA (non-numeric input) means unseeded
if (!is.na(CONFIG_LIST$RANDOM_STATE)) {
  set.seed(CONFIG_LIST$RANDOM_STATE)
}
```

- `RANDOM_STATE = as.numeric(args[77])` yields `NA` for garbage input; the new guard also fixes the latent `if (NA)` hard error.
- Update the comment in `config_file_templates/config_template_for_classification:6` and `config_template_for_classification_connectivity:6`: `random_state=1 # any integer (0 is a valid seed); empty/non-numeric = unseeded`. The two **regression** templates carry the same stale comment; leave them (regression is out of scope — the same falsy-zero pattern exists in `reg_ml_svm*.R:104`; record as a backlog item for the regression track).
- Note for the record: `ml_svm.R:546` passes `randomState = CONFIG_LIST$RANDOM_STATE` to the SHAP call — NA there is a separate concern; check the package tolerates NA or clamp to `NA_integer_`; if it errors, keep the old behavior for that call only and note it.

**Verify:** GC5 (two runs with `random_state=0`, byte-identical key outputs).

## 5. Canary designs (Step 0)

Add to `data/leakage_canary/make_canaries.R` (data) + `run_canaries.sh` (entries + assertions). All entries must be demonstrably **red on the pre-fix tree**; record each red baseline in the addendum.

| Entry | Findings | Data design | Assertion | Expected pre-fix behavior |
|---|---|---|---|---|
| GC1 `gc_group_tuning` | M-F1 (B-N5 warning) | Reuse `canary_group.csv` (16-bit subject fingerprint + weak signal); regular mode, FS on, small-k config | Grep `Total internal cross-validation accuracy` (or the internal-CV accuracy line) from `*_svm_results.txt`: must be at the honest group level (< 0.85), not the fingerprint level (~1.0) | Row-level tuning CV → optimistic internal accuracy ≈ 1.0 |
| GC2 `gc_raw_nested_cv` | M-F2 | `canary_group.csv`; regular mode, FS on, config with `zscore_standardization=TRUE` + `log2_trans=TRUE` + `-u` | Run exits 0 and produces the model RData; nested-CV AUC present and honest-level | Package `log2(x+2)` hard-stop on z-scored input → `fs_failure` → pipeline aborts |
| GC3 `gc_auc_labels` | M-F3, B-N6 | New small unbalanced 3-class set (e.g. 30 rows: class A 8 rows perfectly separable by 2 signal features, B 12 / C 10 random; repeated sampleids ×2; small `svm_cross_k` so ≥1 test fold misses class C) | In `*_svm_results.txt`, the AUC(mean) attached to class **A** ≥ 0.95 and the other two classes' AUCs < 0.95 | Positional extraction scrambles: the ≈1.0 AUC lands under the wrong class label (assertion fails) |
| GC4 `gc_nofs_single_feature` | B-N3, R-H5 (+2f) | New `canary_single_feature_l.csv` (one signal feature + sampleid/groupid/y; reuse `canary_single_feature.csv` shape if sufficient) | (a) `-l` run exits 0, model RData exists; (b) `Rscript` assertion: `svm_rf_selected_features` in the RData excludes `sampleid` | (a) dies "object 'SVM_PERM_METHOD' not found"; (b) N/A (no RData) |
| GC5 `gc_seed_zero` | B-N11 | `canary_group.csv`, `-l`, `random_state=0` via config | Two independent runs produce byte-identical `*_final_svm_model.Rdata` payloads (compare `svm_m$...` coefficients / `all.equal` on the loaded objects) and identical results-txt AUC lines | Unseeded → outputs differ (or, if a coincidental match, the assertion is flaky — compare `set.seed` state effect via results AUCs at minimum; tighten if needed) |
| GC6 `gc_sentinel_fs_failure` | S-M9 | `canary_uk.csv` with a config whose `uni_alpha` is impossibly small (or a tiny-feature dataset + `-u`) so the in-fold screen errors → `fs_failure` | `train_class.sh` exits nonzero **and** stdout/stderr contains the red "CV-rRF-FS-SVM failed" banner; the sentinel string must NOT be the only content check — assert the banner | Exit path is the generic `check_file` "file not found"-style failure; actionable banner never printed |
| GC7 `gc_sentinel_conflict_nofs` | S-M9/N-P2-1 | Dataset with a repeated sampleid carrying two class labels; `-l` mode | `train_class.sh` exits nonzero with the conflicting-sampleid banner | nofs mode skips the check (`LFLAG` guard) → generic downstream failure |

Implementation notes for the harness:

- GC1/GC2/GC5 can share `canary_group.csv`; only GC3 and GC4 need new data. Generate with `make_canaries.R` (deterministic seeds), hand-check the CSVs, commit them.
- Assertion helpers: prefer small `Rscript -e` / `grep` blocks appended to `run_canaries.sh` in the style of `verify_transform_fit.R`.
- Keep every new run's config small-k / small-tree (`config_uk`-style) for runtime.
- Full suite (old + new) must be green at the end of each fix batch, not just at the end of Phase 2.

## 6. Acceptance gate (Phase 2)

1. All new canaries GC1-GC7 green; all pre-existing canaries (G1, G2, T1, T2, U1, RG1-RG3, predict smoke) green on the final tree.
2. Red baselines recorded for every new canary (proves each bug was real).
3. `bash -n` clean on `train_class.sh`, `connectivity_ml.sh`; all touched R files parse (`Rscript -e 'parse("...")'`).
4. One full regular FS run + one full nofs CV-only run on `canary_group.csv` complete end-to-end with the Phase 1 prediction smoke (`run_predict_smoke.sh`) still passing.
5. Results-file wording/contents changes limited to: B-N5/D3/D4 warning lines, the missing-iteration AUC notes, and class-label corrections. No other output format drift (diff review).
6. README version-history entry drafted (§8 bookkeeping).

## 7. Out-of-scope reminders (do not touch in Phase 2)

R-M7 (`dat_transform.R:196` `as.character` — Phase 4/4b), R-L10 (`cv_ml_svm.R` warning-in-sink — 6c), R-M8 (cv `conflicting_sampleid` guard *addition* — 4d; note 2c only wires the existing emitters to the shell), R-M9, M-F4 `adjCV` expression (6e), M-F5 inert knob decision (Phase 5), R-M16's remaining plsda divergence (R-M2, 4c), S-L7's non-guard residue (6a), and anything in the regression files. If a Phase 2 fix turns out to require touching these, stop and report.

## 8. Post-execution bookkeeping

- **README version history:** draft entry `0.5.3-20261217` (or fold into the next dated entry), covering: final-model tuning/internal-CV now group-aware via `sampleIds` (M-F1); regular-mode nested CV runs on raw data with explicit transform flags, matching the documented contract (M-F2/R-M16 — *reported nested-CV numbers may change*); sentinel errors reach the shell with actionable messages (S-M9); nofs single-feature runs complete and persist a clean feature list (B-N3/R-H5); per-class CV AUCs are label-correct (M-F3/B-N6); `random_state=0` is a legal seed (B-N11 — *template comment changed*).
- **Package follow-up (RBioFS):** `rbioClass_svm_perm` should accept/forward `sampleIds` into its refits so the permutation null is group-aware (filed against 0.8.4.20261213; until then the repo prints a warning, D4). Also worth requesting: `rbioClass_svm` could persist `sampleIds` on the model object to make the forward trivial.
- **Package follow-up (e1071mc, added during 2e per D-12):** `.svm_mc_cross_validate`/`one.fold` must handle empty test folds — the group-aware path (D8-activated) crashes with `'names' attribute [2] must be the same length as the vector [0]` (from `predict.svm` on 0 rows) when the unique-sampleid count is of the same order as `cross`, and the corrupted mclapply result surfaces as `r$acc: $ operator is invalid for atomic vectors`. Affects any run with repeated sampleids and small `svm_cross_k` relative to group count; the repo cannot guard this without changing the package call contract.
- **Assessment addendum:** record N-P2-1 (§1.3) and the B-N5 refutation of §9.5's "fixed for free" claim in the assessment file as an addendum section (do not re-edit §9 in place).
- **Session addendum:** append execution records (per-batch verification output, deviations, red baselines) to this file, per the Phase 1 document's §9 pattern.
- **Not tracked in README:** this session file (session-notes convention).

## 9. Implementation prompt (handoff)

> **Task:** Execute Phase 2 of the classification bug-fix roadmap in `/Users/jingzhang/Documents/git_repo/git_nmt_commandline`. Follow `docs/sessions/session-20261217-phase2_silent_correctness_fix_plan.md` exactly; that document (plus Phase 2 of `docs/sessions/session-20261215-classification_bug_fix_roadmap.md` and the findings M-F1, M-F2, R-M16, B-N3, B-N5, B-N6, B-N11, R-H4, R-H5, R-M3, R-M4/M-F8, S-M9 in `docs/sessions/session-20261215-classification_bug_assessment.md`) is your complete spec. Read all three before editing. Decisions D1-D7 in §2 of the plan are already made; implement them as written and do not re-litigate them.
>
> **Hard constraints:**
> - Scope is Phase 2 only (batches 2c, 2a, 2b, 2d, 2e, 2f, 2g + canary harness). Do not fix anything listed in §7 (out-of-scope reminders). If you find a new blocker, stop and report it; do not expand scope.
> - Line anchors were verified at commit `07f5f67`; if the tree has moved, re-locate by content, never edit blind.
> - In shell scripts remember the repo convention: `0` is true, `1` is false for all FLAG variables.
> - Minimal diffs. Do not refactor, re-quote, or re-format untouched lines. Reuse existing helpers (`has_repeated_sampleid`, existing sink structure, existing NA-reporting loops).
> - Canary-first: build the Step 0 harness and record each new canary's RED failure on the pre-fix tree BEFORE the corresponding fix commit. Never weaken an assertion to get a pass. After every fix commit, the full canary suite (old + new so far) must be green.
> - One commit per step in the §3 order (0, 2c, 2a, 2b, 2d, 2e, 2f, 2g), messages naming the finding IDs. Do not push.
> - Verification after every batch per §4/§6: targeted canary assertions, `bash -n` on touched shells, `parse()` on touched R files, and the full suite before declaring the phase done.
>
> **Batch contents (full details in §4 of the plan doc):**
> - **Step 0 (canaries):** GC1-GC7 per §5; new data via `make_canaries.R`; red baselines recorded.
> - **2c (S-M9, N-P2-1):** close the sink before `cat(ERROR_FLAG); quit()` in `ml_svm.R` (~:243) and `cv_ml_svm.R` (~:205), keeping the check before feature extraction; replace the exact-match `case` blocks in `train_class.sh` (~:218) and `connectivity_ml.sh` (~:242) with `grep -qx` line checks per decision D1; `conflicting_sampleid` checked in all modes, `fs_failure` only when `LFLAG=1`.
> - **2a (M-F1, B-N5/D4, D3):** add `sampleIds` to the four final-model `rbioClass_svm()` calls per the §4.3 table; add the two warning lines (perm row-level, boot tuning) where repeated sampleids exist.
> - **2b (M-F2/R-M16):** `ml_svm.R` nested CV consumes `training_raw` with `zscore=tr$zscore`, `minmax=tr$minmax`, `center.scale = isTRUE(tr$minmax) || isTRUE(tr$zscore)` per D5; nothing else in the transform pipeline changes.
> - **2d (B-N3, R-H4, R-M3, R-M4/M-F8):** `CONFIG_LIST$SVM_PERM_METHOD` at `ml_svm_nofs.R:246`; `<<-` in both nofs AUC handlers; `na.rm=TRUE` in the flagged mean/sd sites; tryCatch around both nofs ROC blocks; pre-initialize all `save()`-list objects on all paths in all four ML scripts.
> - **2e (M-F3, B-N6):** name-based extraction at all six `svm.roc_object[[i]]` sites per the §4.6 pattern; `factor(tr_i$y)` (drop forced levels) at `dat_transform.R:184`, classification branch only.
> - **2f (R-H5):** exclude `sampleid` from the single-feature `svm_rf_selected_features` in `ml_svm.R:199` and `cv_ml_svm.R:156`; audit internal consumers.
> - **2g (B-N11/D6):** `if (!is.na(CONFIG_LIST$RANDOM_STATE)) set.seed(...)` at all four sites; update the classification config-template comment.
>
> **Deliverables:** the eight commits; the extended canary suite with recorded red baselines; a session addendum appended to the plan file recording per-batch verification output, any deviation with justification, and the drafted README version-history bullet per §8. Report anything you could not execute as specified instead of improvising.

## 10. Execution addendum (to be filled during execution)

### 2026-12-17 — Step 0: GC1-GC7 red-baseline execution (pre-fix tree @ 206aa7a)

Environment: pre-fix tree (HEAD 206aa7a), RBioFS 0.8.4.20261213, macOS (12 cores,
single-core pipeline default PSETTING=FALSE). GC entries executed via a truncated
copy of `run_canaries.sh` (legacy entries omitted) into `/tmp/p2_canaries2`;
GC-harness runtime 343 s, harness exit 1 (expected red).

Verdicts (all seven verdict-gated canaries RED, each matching the §5 prediction):

| Entry | Verdict | Red evidence (one-liner) |
|---|---|---|
| GC1 | BLOCKED (evidence-only) | pre-fix internal-CV accuracy 0.84375 (< 0.85, not the predicted ~1.0); see blocker note below |
| GC2 | FAIL (as predicted) | exit=1, no model RData; results txt: "The uni.log2trans = TRUE transform produced non-finite values (NaN/Inf) for 3 feature(s)" + `fs_failure` swallowed in the sink → generic "Output SVM model file cannot be found" abort |
| GC3 | FAIL (as predicted) | "Final CV A/B/C AUC(mean)" = 0.95 / 0.625 / **NA**: positional extraction hit an NA slot (4-subject class A cannot fill every 8-fold test set; `mean` without `na.rm` yields NA) |
| GC4a | FAIL (as predicted) | exit=1, no RData; R log: "Error: object 'SVM_PERM_METHOD' not found" (bare lookup at ml_svm_nofs.R:246) |
| GC4b | FAIL (as predicted) | run completes but loaded `svm_rf_selected_features` = `sampleid,F_sig` (ml_svm.R:199 keeps sampleid) |
| GC5 | FAIL (as predicted) | two `random_state=0` runs: model RData **not byte-identical** and results-txt AUC(mean) lines differ (0.667 vs 0.807-class spread); `if (CONFIG_LIST$RANDOM_STATE)` treats 0 as FALSE → unseeded |
| GC6 | FAIL (as predicted) | exit=1 via generic "Output SVM model file cannot be found"; **no** "CV-rRF-FS-SVM failed" banner (sentinel cat'ed inside the sink; "No statistically significant features found" only in the results txt) |
| GC7 | FAIL (as predicted) | exit=1 via generic file-not-found; **no** conflicting-sampleid banner; `conflicting_sampleid` sentinel visible only in the processing shell log (LFLAG guard at train_class.sh:219 skips the case check in -l mode) |

GC5 determinism sub-test (validates the assertion's green side): two runs with
`random_state=1` (`config_seed1`, temporary copy, removed after the test) produced
**byte-identical** model RData (`cmp` clean), identical AUC lines, and
`all.equal`-IDENTICAL `svm_m` / `final_cv_auc` / `dat_transform_param` /
`svm_rf_selected_features` (2 runs, 193 s). No timestamp contamination in the
RData, so the byte-compare form of the GC5 assertion is sound.

Data determinism: re-running `make_canaries.R` regenerates all 11 CSVs
byte-identically (verified in an isolated copy). New seeds: `set.seed(20261217)`
block for canary_gc2/gc3/gc7; existing seed blocks untouched.

**GC1 blocker (stop-and-report per the task rules).** GC1 cannot demonstrate a
red→green transition as specified, for two independent reasons:
1. Pre-fix red fails to materialize: with FS on, nested CV keeps only 3
   collision-prone fingerprint bits (F_fp02/F_fp03/F_fp04), diluting row-level
   memorization to 0.84375 — already below the 0.85 threshold. (With the full
   18-feature set, i.e. `-l`-like input, row-level `tot.accuracy` = 1.0 as
   predicted, but `-l` bypasses the tuning path M-F1 concerns.)
2. Post-fix green cannot materialize on the default single-core path: in
   e1071mc, `svm_mc.default` takes the plain `svm.default(cross=...)` branch
   whenever `n_cores <= 1`, ignoring `sampleIds` entirely; `tune_mc`/
   `tune.control` carry `sampleIds` but the RBioFS call path runs single-core
   (PSETTING=FALSE → n_cores=1). Verified empirically: on the identical
   minmax-transformed training matrix, manual group-aware 5-fold CV gives
   0.776 vs row-level 0.922, while the package's "group-aware" call reports
   0.977 (tuned gamma 0.444) — i.e. the group path was silently skipped.
   So fix 2a (pass `sampleIds` to the final-model `rbioClass_svm()` calls)
   cannot move `tot.accuracy` unless the package call also forces `n_cores > 1`
   when `sampleIds` is supplied, or the canary runs under the parallel flag.
GC1 is therefore wired into the harness as an evidence-only BLOCKED entry (run
+ record accuracy, not verdict-gated). Recommended plan revision: extend 2a to
pass `n_cores` explicitly whenever `sampleIds` is non-NULL, then re-enable the
GC1 verdict (threshold < 0.85, grep the **stdout** log — the accuracy line is
cat'ed to stdout, not the results txt; see deviation D-5).

Deviations from §5 (all recorded here per the addendum convention):

- **D-1 (GC2 data):** `canary_group.csv` cannot be reused — its raw values go
  below -2 (F_sig min -2.39, F_noise min -2.66), so the package's in-fold
  `log2(x+2)` gate would abort post-fix runs too. New `canary_gc2.csv` (40
  rows, unique sampleids, count-like features, raw min 0.05 > -2; z-scoring
  pushes mins to -2.2..-2.9, tripping the gate pre-fix). 194/200 random
  2/3-row subsets trip the gate; `on_fold_error=abort` needs only one.
- **D-2 (GC4 split):** GC4 split into GC4a (`-l` single-feature → B-N3 crash)
  and GC4b (FS single-feature → R-H5 `sampleid` in the persisted feature
  list), reusing the existing `canary_single_feature.csv` (sufficient shape,
  no new data needed).
- **D-3 (git tracking):** `data/` is in `.gitignore` and the whole canary
  harness was previously untracked. Committed via `git add -f data/leakage_canary/`
  (matches the task scope and makes the suite self-contained). A `.gitignore`
  negation (`!data/leakage_canary/`) is the cleaner long-term fix — left as a
  maintainer decision, not committed here.
- **D-4 (GC3 data/k):** new `canary_gc3.csv` (30 rows, 15 subjects ×2, A=4/B=6/C=5
  subjects, A perfectly separable via F_s1/F_s2) with `svm_cross_k=8` so the
  4-subject class A misses ≥2 test folds deterministically (rep_len fold
  assignment), forcing the NA-scramble red path.
- **D-5 (GC1 grep target):** the "Total internal cross-validation accuracy"
  line goes to stdout (ml_svm.R:822), not `*_svm_results.txt`; §5's
  results-txt grep target was wrong. Evidence-only entry greps the stdout log.
- **Harness robustness:** all GC regexes written backslash-free (`AUC[(]mean[)]`
  character classes) after `Rscript -e` backslash handling proved fragile
  through the shell layer; GC runners tolerate nonzero `train_class.sh` exits
  and collect PASS/FAIL verdicts, exiting 1 if any fail — the same harness
  works red (pre-fix) and green (post-fix). GC6/GC7 intentionally require a
  nonzero exit even when green (banner + abort is the fixed behavior).

### 2026-12-17 — Existing-suite baseline on the pre-fix tree

Execution had to be split because background jobs are capped at 1 h here and
the legacy suite exceeds that:

- **Invalid first attempt:** the baseline ran `run_canaries.sh` live while GC
  blocks were being appended to the same file; bash's incremental re-parse hit
  a shifted byte offset → "line 96: syntax error" after G1 (rc=2). Re-run from
  a **frozen copy** (`_baseline_pre_gc.sh`, lines 1-101 of the pre-GC harness,
  deleted before commit). Lesson recorded: never edit a script while a job
  executes it.
- **Slices:** G1+G2+T1 in `/tmp/p2_baseline2` (killed mid-T2 by the 1 h cap;
  all three exit=0 before that); T2+U1 in `/tmp/p2_baseline3` (slice A,
  2093 s, both exit=0); RG1-3 in `/tmp/p2_baseline3` (slice B, RG runs
  exit=0). `verify_transform_fit.R` re-run manually against the split OUT
  dirs (slice B's verify aborted only because T1's artifacts live in
  baseline2): **both PASS** — T1 regular: `dat_transform_param` matches the
  training-only fit (128/160 rows recovered); T2 CV-only: matches the
  whole-dataset fit (160/160).
- **Summary numbers (honest levels, as expected pre-fix for these entries):**
  G1 nested-CV AUC(mean) 0.65, final-CV 0.775; G2 final-CV 0.875; T1 0.880;
  T2 0.858; U1 nested 0.911, final 0.933; RG1 final-CV RMSE 1.160 (sd 0.279),
  RG2 1.111 (sd 0.321), RG3 1.204 (sd 0.222) — all three "Group-aware CV
  folds: ON (sampleid-level)".
- **Smoke suite:** P1 PASS, P2 PASS (first job, ~20 min combined); P4, P5,
  P0 PASS (399 s, reusing the existing P1/P2 models; independent of P3).
  P3 (connectivity, **default** configs — not the small-k canary configs)
  needs > 1 h for its nested CV and exceeded the background cap twice;
  relaunched detached (new session, marker `/tmp/p2_baseline/P3_DONE`, log
  `/tmp/p2_baseline/log_p3`): **P3 PASS**, 5318 s (~89 min; the detached
  launch survived the harness's 1 h cap). Phase 1 precedent: its full-suite
  run was also wall-killed (~10 h) and re-run from a frozen copy — same
  approach used here. **Full existing-suite baseline: 14/14 green** (G1, G2,
  T1, T2, U1, RG1-RG3, verify ×2, P0-P5) on the pre-fix tree.
- **Cross-check vs the Phase 1 record (session-20261215 addendum):** RG1/RG2/RG3
  final-CV RMSE 1.1603/1.1110/1.2044 and U1 final-CV AUC 0.9328 are
  **bit-identical** to the Phase 1 recorded values — the pre-fix tree and the
  canary data reproduce Phase 1 exactly. (Phase 1's note "U1 nested-CV AUC
  0.65" matches today's **G1** nested value; today's U1 nested is 0.911 —
  likely a transcription mix-up in the Phase 1 note, not a tree difference;
  flagged, not investigated further.)


### 2026-12-17 — Batch 2c execution (post-fix tree, base 70517f4)

Scope: S-M9, N-P2-1 (+ S-L7 parity slice in `connectivity_ml.sh`). Files:
`R_files/ml_svm.R`, `R_files/cv_ml_svm.R`, `train_class.sh`, `connectivity_ml.sh`.

R side: both FS scripts now `sink()` **before** `cat(ERROR_FLAG); quit()` (and the
lowercase `error_flag` twin in `cv_ml_svm.R`), so the sentinel reaches stdout
instead of the results txt; the check stays before the feature-extraction lines
and the explanatory comment is preserved (extended). The `conflicting_sampleid`
emitters (`ml_svm.R:146-149`, `ml_svm_nofs.R:150-153`) verified to cat before any
sink opens (first sink in `ml_svm_nofs.R` is at :231) — no change. No cv-twin
conflicting guard added (R-M8, Phase 4); R-L10 untouched.

Shell side (D1): the exact-match `case` blocks replaced by two `grep -qx`
line checks in both `train_class.sh` and `connectivity_ml.sh`:
`conflicting_sampleid` unconditional (all modes); `fs_failure` under
`[ $LFLAG -eq 1 ]`, matching the old guard and the FS-script reachability
(`scripts/sys_init_class_2d.sh` defaults LFLAG=1, `-l` sets 0 → nofs).
`connectivity_ml.sh` gains the previously missing `conflicting_sampleid` branch
and the truncated "See" banner is replaced with the full actionable message
(S-L7 parity slice; other S-L7 residue left for Phase 6).

Verification:

- `bash -n train_class.sh connectivity_ml.sh` clean;
  `Rscript -e 'invisible(parse(...))'` clean on both touched R files.
- **GC6 GREEN:** `exit=1` + banner
  `ERROR: CV-rRF-FS-SVM failed. Program terminated. Try a larger uni_alpha value or run the command without -u or -k.`
  + `Total run time: 17s`; sentinel absent from the results txt (grep count 0).
- **GC7 GREEN:** `exit=1` + banner
  `ERROR: Samples with shared sample IDs have different class labels. Program terminated.`
  + `Total run time: 12s` — the conflicting-sampleid check now fires in `-l` mode.
  Both run via a frozen trimmed copy of `run_canaries.sh` (setup + GC helpers +
  GC6/GC7 blocks only), harness exit 0, "All GC canaries passed."
- **Normal-path regression** (canary_group.csv, small-k configs, `/tmp/p2_2c/`):
  - regular FS run (config_gc1): `exit=0`, 47 s, model RData present,
    nested CV AUC(mean) 0.707 (honest level), final-CV 0.789; no sentinel/banner
    strings in stdout log or results txt.
  - regular nofs run (config_linear, `-l`): `exit=0`, 8m50s,
    `nofs_canary_group_final_svm_model.Rdata` present, final-CV AUC(mean) 0.875
    (identical to the G2 baseline value); no sentinel/banner leakage.
- **GC4a spot-check:** still red as expected pre-2d (`exit=1`,
  `Error: object 'SVM_PERM_METHOD' not found`), and the failure path prints no
  fs_failure/conflicting banner — failure mode unchanged by this batch.

Deviations (continuing the D-n sequence; D8 reserved, not used):

- **D-6 (harness execution, no code impact):** the trimmed GC6/GC7 copy run from
  `/tmp` resolved its dirname-based `REPO` to `/`, giving `exit=127`
  (train_class.sh not found). Fixed in the frozen copy only by pinning
  `REPO` to the repo path; `run_canaries.sh` itself untouched. First attempt's
  FAIL lines are invalidated by this and were re-run to the green results above.

No code-level deviations from §4.2 / decision D1.

### 2026-12-17 — Batch 2a execution (incl. D8) (post-fix tree, base c67aa89)

Scope: M-F1 (sampleIds into the four final-model `rbioClass_svm()` fits), B-N5
warning per D4, D3 boot-tuning warning, D8 n_cores extension, GC1 verdict
re-enabled. Files: `ml_svm.R`, `ml_svm_nofs.R`, `cv_ml_svm.R`,
`cv_ml_svm_nofs.R`, `run_canaries.sh`.

**D8 record (approved orchestrator decision, user-signed 2026-12-17).** In the
four final-model `rbioClass_svm()` calls, when repeated sampleids exist, force
`n_cores = max(as.integer(CORES), 2L)` instead of bare `CORES`. Evidence for the
need: e1071mc's `svm_mc.default` takes the plain `svm.default(cross=...)` branch
whenever `n_cores <= 1`, dropping `sampleIds` entirely (Step 0 blocker note:
package reported 0.977 vs manual group CV 0.776 on identical data), so without
the force the M-F1 fix is inert on the default single-core path (PSETTING=FALSE
→ CORES=1). Re-verified in the installed source today: `svm_mc.default` branches
on `cross <= 0L || n_cores <= 1L`; the parallel branch routes through
`.svm_mc_cross_validate` (mclapply + `.svm_mc_assign_folds(..., sampleIds)`);
`tune_mc` forwards `tunecontrol$sampleIds` in both branches. The force applies
only when `has_repeated_sampleid`; the unique-id path passes bare `CORES`
(unchanged). Cost is minimal (`.svm_mc_run_train` only sets BLAS threads;
`.svm_mc_cross_validate` uses mclapply). `has_repeated_sampleid` already existed
in `ml_svm.R`/`ml_svm_nofs.R`; added to the two cv scripts (same one-liner,
computed on `ml_dfm` right after load).

Code changes: `sampleIds` passed in all four final-model fits (`training_sampleid`
for the regular twins' train split; `ml_dfm$sampleid` for the cv twins' whole
dataset — both row-aligned with the fit matrix; the package validates
length == nrow(x) and errors loudly on misalignment). B-N5/D4 and D3 warning
blocks cat one/two lines into the results file before each
`rbioClass_svm_perm(...)` call when repeated sampleids exist (perm refits
row-level; bootstrap tuning not group-aware). GC1 rewired from evidence-only
BLOCKED to verdict-gated: exit 0 + model RData + stdout internal-CV accuracy
< 0.85 (deviation D-5 target) + fix-engagement checks (`svm_m$sampleIds`
non-NULL, `svm_m$n_cores >= 2`).

Verification:

- `bash -n run_canaries.sh` clean; `parse()` clean on all four R files.
- **GC1 GREEN** (frozen trimmed harness, `/tmp/p2_2a/`): `exit=0`,
  `GC PASS GC1`, harness exit 0. Internal-CV accuracy **0.75** (honest group
  level, < 0.85; pre-fix evidence-only run measured 0.84375, and row-level
  `-l`-like input reaches 1.0). Fix-engagement: `svm_m$sampleIds` non-NULL
  (length 128 = train split), `svm_m$n_cores = 2` while stdout shows
  `Parallel computing: OFF` — the D8 force demonstrably engaged.
  `tot.accuracy` 75 (vs the inflated row-level values in Step 0's evidence).
- **B-N5 warning present** in GC1 and G2-spot results txt (1 line each; the D3
  boot warning correctly did not fire — both configs use
  `svm_cv_tune_method="cross"`).
- **G2-style nofs spot-check** (canary_group.csv, `-l`, config_linear,
  `/tmp/p2_2a/g2spot`): `exit=0`, 9m15s, `nofs_canary_group_final_svm_model.Rdata`
  present, `svm_m$sampleIds` length 128, `n_cores=2`. Final-CV AUC(mean) 0.775
  vs the 0.875 pre-fix baseline: expected consequence of M-F1 (the tuned
  cost/gamma now come from group-aware tuning, so the model differs); G2's
  harness entry is exit-gated and stays green.
- **G1 (CV-only canary)** (no `-m`, default config, `/tmp/p2_2a/g1`): `exit=0`,
  nested-CV AUC(mean) **0.65 — identical to the pre-fix baseline** (G1's gated
  metric), `Group-aware CV folds: ON (160 sample IDs, 40 unique)`,
  `svm_m$sampleIds` length 160, `n_cores=2`, `tot.accuracy` 0.675. Observed
  shift: final-CV AUC(mean) 0.775 → 0.95. Cause is RNG/fold-assignment
  variance, not a code-path regression: batch 2a touches nothing that feeds
  `group_aware_svm_cv` except the RNG state (nested CV — including feature
  selection — completes before the final fit; the D8 multi-core tuning branch
  consumes RNG differently, so `make_cv_folds` draws different folds). Probe:
  `group_aware_svm_cv` re-run standalone on the G1 feature frame (14 selected
  fingerprint bits, minmax=TRUE, k=10) at seeds 101/102/103 gave mean accuracy
  0.775/0.725/0.600 (fold variance), and a subject-level label-permuted NULL
  gave 0.575/0.475 (chance) — the estimator itself stays honest. Recorded as a
  variance observation, not a defect; the final-CV value on this canary is
  fold-draw dependent and was never verdict-gated.

Deviations (continuing the D-n sequence; decision number D8 is the
orchestrator-reserved label for the n_cores extension above, distinct from the
D-n deviation sequence):

- **D-7 (warning placement):** the plan said the B-N5/D3 warnings could go
  "inside the surrounding sink", but in all four scripts the perm call sits
  outside any open sink (the CV-modelling sink closes before the permutation
  section). Implemented as a short `sink(append)/cat/sink()` block immediately
  before each `rbioClass_svm_perm(...)` call, guarded by `has_repeated_sampleid`,
  writing into the results file — same destination and semantics as specified.
- **D-8 (GC1 verdict composition):** the GC1 verdict asserts the honest-level
  threshold (< 0.85) AND the fix-engagement checks (`sampleIds` non-NULL,
  `n_cores >= 2`) in one entry, so a future regression that silently drops
  `sampleIds` or the D8 force fails the canary even if the accuracy threshold
  happens to hold. No assertion was weakened relative to the Step 0
  recommendation.

### 2026-12-17 — Batch 2b execution

Scope: M-F2/R-M16 per D5 in `ml_svm.R` only. **Status history:** the code
change was verified to the limit of its scope but initially left uncommitted —
the GC2 verdict could not go green on the committed canary data for a reason
unrelated to the fix (blocker analysis below), and repairing it required
touching Step-0 canary files outside the 2b commit scope. The orchestrator
approved repair option (a) (regenerate `canary_gc2.csv` with ~60 count-like
features); the repair is recorded in the "GC2 canary data repair (D-9)"
subsection below and was committed separately BEFORE the 2b code commit.

Code change (as specified): the regular-mode nested-CV
`rbioClass_svm_ncv_fs_v3` call now receives the RAW training matrix
(`training_raw`, x/y/sampleIds) with `center.scale = isTRUE(tr$minmax) ||
isTRUE(tr$zscore)` and explicit `zscore = isTRUE(tr$zscore)`,
`minmax = isTRUE(tr$minmax)` — mirroring `cv_ml_svm.R` exactly (isTRUE wrappers
included). `SVM_CV_CENTRE_SCALE` is now inert for this call in regular mode
(D5). Nothing else changed: final-model transform, `ml_dfm` visualization
transform, `group_aware_svm_cv(training_raw)`, single-feature branch, and the
final-model `center.scale` are untouched. `parse()` clean. Formals of
`rbioClass_svm_ncv_fs_v3` re-verified (x, y, ..., center.scale, zscore, minmax,
sampleIds all present).

Verification (in-scope items):

- **GC1 re-run post-2b (frozen trimmed harness, `/tmp/p2_2b/`): GREEN** —
  exit=0, `GC PASS GC1`, internal-CV accuracy 0.75 (unchanged from the 2a run),
  nested-CV AUC(mean) 0.707 (honest), model RData present,
  `Group-aware fold assignment: ON (128 sample IDs, 32 unique)`. This run also
  serves as the "one regular FS run on canary_group.csv, small-k config, fresh
  -o under /tmp/p2_2b" item: exit 0, RData present, nested-CV AUC present.
- **GC2 contract demonstration (disposable, no repo files touched):** with a
  /tmp copy of `config_gc2` whose only change is `uni_alpha=0.05 -> 0.5`, the
  regular `-u` run on `canary_gc2.csv` completes: **exit=0**,
  `canary_gc2_final_svm_model.Rdata` present, nested-CV AUC(mean) **0.771**
  (honest level, < 0.95), final-CV 0.794, zero `fs_failure`/banner strings.
  The pre-fix failure mode (log2(x+2) non-finite gate on z-scored input) is
  gone — the run now reaches the in-fold screening stage, which is exactly the
  D5 contract. So the 2b fix satisfies GC2's intended assertions; the committed
  GC2 entry fails only on the screening-significance step (below).

**BLOCKER — GC2 canary data/config defect (Step 0), precisely characterized.**
The package's in-fold univariate screen (`nested_cvfs_func` in RBioFS
0.8.4.20261213) runs limma on `log2(x+2)` values after `uni_PreProc(...,
normMethod="quantile")` quantile normalization. Quantile normalization is
designed for high-probe data (the harness header already notes U1 "needs ~60
features"); `canary_gc2.csv` has only **5 features**, and quantile
normalization rank-collapses them onto a common 5-value distribution per
sample, destroying the planted d≈1.0 signal: on the full data the plain limma
screen gives F_c1 p=2e-4 but the quantile-normalized screen gives F_c1
p=0.22 and ranks the NOISE feature F_n1 first (p=0.0095). Simulation of 60
random 3-fold splits through the exact package screen path: **53/180 folds
(~30%) find zero significant features at uni_alpha=0.05**, so with
`on_fold_error=abort` (package default; the repo passes no override) a 3-fold
nested CV run fails with "No statistically significant features found" ->
`fs_failure` with ~89% probability per run, regardless of the transform
contract. This was invisible pre-fix because the log2 gate always aborted the
run earlier. Observed post-2b committed-harness run: exit=1, `fs_failure`
banner (the 2c sentinel path working correctly), no model RData.

Why not fixed in-scope: repairing GC2 requires changing the canary data or
config (options: (a) regenerate `canary_gc2.csv` with ~60 count-like features
like `canary_uk.csv`, re-verifying that the pre-fix red still materializes via
the z-score -> log2 gate on the new data; (b) raise `config_gc2`'s `uni_alpha`,
which is unreliable at 5 features even at 0.5 for all-folds coverage; (c) keep
GC2 as a documented evidence-only entry). All three touch Step-0 files outside
the 2b commit scope, and (a)/(b) change the red-baseline record, so this is an
orchestrator decision. Adding `on_fold_error="skip"` in `ml_svm.R` was
rejected: it would weaken nested-CV semantics (folds silently dropped) to
paper over a canary-data defect.

**Post-repair verification (after D-9 repair commit `2580eb5`, with the 2b
code in place):** frozen GC1+GC2 harness, fresh OUT (`/tmp/p2_2b/runs2`),
harness exit 0, "All GC canaries passed.":

- **GC2 GREEN:** exit=0, `canary_gc2_final_svm_model.Rdata` present, nested-CV
  AUC(mean) **0.644** (honest level, below the 0.95 assertion ceiling),
  final-CV 0.829, internal-CV accuracy 0.78, zero
  `fs_failure`/banner/`non-finite` strings in stdout or results txt;
  in-fold screening selected the planted signal features (F_s1, F_s3).
- **GC1 re-check GREEN:** exit=0, internal-CV accuracy 0.75, nested-CV
  AUC(mean) 0.707, final-CV 0.725, model RData present. The GC1 entry is
  itself a fresh regular FS run on `canary_group.csv` with the small-k
  `config_gc1` under a fresh `-o`, satisfying the §4.4 regular-FS item.
- Red→green transition for GC2 is now demonstrated end-to-end on the repaired
  data: pre-fix red (gate trip, `2580eb5` addendum) → post-fix green.

Deviations: none in code. Execution history: the batch was initially held
uncommitted per the stop-and-report rule pending the canary decision; the
orchestrator approved repair option (a) (D-9 below), the canary repair was
committed first, and 2b then committed on top.

### 2026-12-17 — GC2 canary data repair (D-9, orchestrator-approved option (a))

New `canary_gc2.csv` design (block 8 of `make_canaries.R`, dedicated
`set.seed(20261218)`; the original 20261217-block gc2 draws are retained
in place as an RNG-stream reservation so `canary_gc3.csv` / `canary_gc7.csv` —
whose red baselines were recorded against the current CSVs — regenerate
byte-identically; verified by full-script re-run + `cmp`, only
`canary_gc2.csv` changes, and a second re-run reproduces the new CSV
byte-identically):

- 40 rows, unique sampleids (group-awareness is not the variable under test),
  60 count-like features: 3 signal `F_s1..F_s3 = rpois(4) + 2*I(TC)`
  (realized pooled d 1.16 / 0.67 / 0.85) + 57 noise `rpois(5)`. All values
  non-negative integers → raw min 0 > -2, so the package's log2(x+2) gate
  passes on raw data post-fix, while the pre-fix z-scored input pushes the
  many exact Poisson zeros to z ≈ -2.2 and trips the non-finite gate.
- `config_gc2` UNCHANGED (`uni_alpha=0.05`, `zscore=TRUE`, `log2=TRUE`, `-u`):
  no assertion or config weakening.
- Pre-commit simulation through the exact package screen path (log2 →
  `uni_PreProc` quantile → limma/eBayes, TC-HC contrast, p ≤ 0.05), 60 random
  3-fold splits: **0/180 folds with zero significant features** (old data:
  53/180), mean 4.1 significant features/fold, signal features dominate the
  selection counts (F_s1 167, F_s3 116, F_s2 40 of 180).

**Re-recorded GC2 RED baseline on the pre-fix tree** (HEAD `e0b8a96` with the
2b diff stashed by pathspec; `git stash pop` afterwards, diff verified
byte-identical via `cmp` of the before/after `git diff` output): GC2 harness
run exit=1 → `GC FAIL GC2`, `train_class.sh` exit=1, **no model RData**,
results txt: "The uni.log2trans = TRUE transform produced non-finite values
(NaN/Inf) for 58 feature(s): input values below -2 are invalid for log2(x +
2)" + the 2c red banner "ERROR: CV-rRF-FS-SVM failed. Program terminated.
Try a larger uni_alpha value or run the command without -u or -k." on stdout.
The `fs_failure` sentinel is on **stdout**, not the results txt — the
committed 2c batch moved it out of the sink by design (decision D1); the
prompt's "sentinel in results txt" phrasing predates that check. Same red
failure mode as the original Step-0 baseline (gate trip → sentinel → abort),
now on the repaired data.

Deviation:

- **D-9 (canary-data repair, orchestrator-approved):** `canary_gc2.csv`
  regenerated with 60 count-like features (block 8 of `make_canaries.R`,
  new seed 20261218; old draws kept as RNG-stream reservation). Justification:
  the Step-0 5-feature design was not viable — the package's in-fold
  quantile normalization collapses 5-probe data and ~30% of folds found zero
  significant features at `uni_alpha=0.05`, so with `on_fold_error=abort` GC2
  was red regardless of the M-F2 fix (discovered during 2b verification; full
  analysis in the blocker section above). Repair is data-only: no assertion,
  config, or harness change; the red baseline was re-recorded on the pre-fix
  tree before committing.

### 2026-12-17 — Batch 2d execution (post-fix tree, base 52b8cc0)

Scope: R-H4, R-M3, R-M4/M-F8, B-N3. Files: `ml_svm_nofs.R`, `cv_ml_svm_nofs.R`,
plus shared save-safety in `ml_svm.R`, `cv_ml_svm.R`. Anchors re-located by
content (tree moved since `07f5f67`: B-N3 now at `ml_svm_nofs.R:251`, R-H4 at
`:341`, etc.).

Code changes:

- **B-N3:** `ml_svm_nofs.R:251` bare `SVM_PERM_METHOD` → `CONFIG_LIST$SVM_PERM_METHOD`
  (the cv nofs twin already used the qualified name; FS twins too).
- **R-H4:** `out[j] <- NA` → `out[j] <<- NA` in both nofs per-fold error handlers
  (mirrors the FS twins' existing `<<-`).
- **na.rm:** `na.rm = TRUE` added to all remaining `mean`/`sd` calls over
  `final_cv_auc`/`rffs_nested_cv_auc`: `ml_svm_nofs.R` (2 lines),
  `cv_ml_svm_nofs.R` (2), `ml_svm.R` nested block (2), `cv_ml_svm.R` nested +
  final blocks (4). Grep-verified: zero `mean(`/`sd(` over those two objects
  without `na.rm` remain in `R_files/` (`ml_svm.R` final block already had it).
- **R-M3:** both nofs ROC blocks (sink-open through the last
  `rbioClass_svm_roc_auc` call) wrapped in `tryCatch`; the handler cats the
  error message into the results txt (sink still open when it runs), no
  sentinel; the trailing `sink()` sits after the tryCatch so it always closes
  — no sink leaks, the model still saves.
- **R-M4/M-F8 save safety:**
  - `ml_svm_nofs.R`: `final_cv_auc`/`svm_m_training_svm_roc_auc`/
    `svm_m_test_svm_roc_auc` pre-initialized to `NA` before the guarded block.
  - `cv_ml_svm_nofs.R`: `final_cv_auc`/`svm_m_training_svm_roc_auc`
    pre-initialized (`svm_m_test_svm_roc_auc` is not in its save list); plus
    `dat_transform_param <- NULL` (D-11 below).
  - FS twins, multi-feature path: `ml_svm.R` gains
    `rffs_nested_cv_auc`/`svm_m_training_svm_roc_auc`/`svm_m_test_svm_roc_auc`
    NA pre-inits (single-feature branch and `final_cv_auc` were already
    covered); `cv_ml_svm.R` gains `rffs_nested_cv_auc`/`final_cv_auc`/
    `svm_m_training_svm_roc_auc` NA pre-inits. This closes the hole where the
    first nested tryCatch fails and the extraction handler's local
    `rffs_nested_cv_auc <- NA` never reached globalenv.

Item 6 of §4.5 (dead `cat` after `next`, R-L2/6b) **skipped** per instruction
to keep the diff minimal.

Verification:

- `parse()` clean on all four R files.
- **GC4a GREEN** (frozen trimmed harness, REPO pinned per D-6, `/tmp/p2_2d/gc4`):
  `-l` single-feature run `exit=0`, `nofs_canary_single_feature_final_svm_model.Rdata`
  present, `GC PASS GC4a`. Pre-fix red (Step 0): `exit=1`, no RData,
  `Error: object 'SVM_PERM_METHOD' not found`.
- **GC4b confirmed still red ONLY on its assertion** (expected until 2f): run
  `exit=0`, model RData present, verdict fails solely on
  `svm_rf_selected_features includes sampleid: sampleid,F_sig` — the R-H5
  feature-list defect at `ml_svm.R:199`, not a new error introduced by 2d.
- **`-l` run on `canary_group.csv`** (config_linear, fresh `-o /tmp/p2_2d/g2spot`):
  `exit=0`, model RData present; `final_cv_auc` fold values TC/HC =
  0.50,0.50,0.75,0.50,0.50,1.00,1.00,1.00,1.00,1.00 — **no spurious 0.0
  entries**, no NA; AUC(mean) 0.775 (identical to the 2a-recorded baseline);
  `svm_m_training_svm_roc_auc`/`svm_m_test_svm_roc_auc` are real
  `svm_roc_auc` objects (not the NA pre-inits).
- No shell changes; `bash -n` not applicable.

Deviations (continuing the D-n sequence after D-9):

- **D-10 (R-M3 guard shape):** §4.5 says wrap "from the sink-open through the
  `svm_m_test` ROC call". Implemented as: sink-open stays outside the
  tryCatch; the block body (everything up to and including the last ROC call)
  is the guarded expression; the handler cats into the results txt via the
  still-open sink; the closing `sink()` sits after the tryCatch so it always
  runs. Guarded region is identical in effect; sink discipline verified by
  inspection (single open/close pair, handler cannot bypass the close). The
  guarded bodies are NOT re-indented — the minimal-diff constraint outweighs
  cosmetic re-indentation of ~100 untouched-semantics lines per file.
- **D-11 (cv_ml_svm_nofs.R `dat_transform_param`):** added
  `dat_transform_param <- NULL` pre-init although §4.5 item 5 lists only the
  three AUC/ROC names. Justification: `dat_transform_param` is in that
  script's save list and is assigned only when a transform flag is TRUE, so
  the all-FALSE config leaves `save()` failing on an undefined object — the
  exact R-M4/M-F8 class of bug; `cv_ml_svm.R:267-269` explicitly deferred this
  half to batch 2d.

### 2026-12-17 — Batch 2e execution (post-fix tree, base 4710453)

Scope: M-F3 (name-based per-class AUC extraction), B-N6 per D7 (per-fold
factor levels). Files: `ml_svm.R`, `ml_svm_nofs.R`, `cv_ml_svm.R`,
`cv_ml_svm_nofs.R`, `dat_transform.R` + canary-data repair (D-12).

Code changes:

- **M-F3:** all six positional `svm.roc_object[[i]]` sites replaced with
  name-based extraction per §4.6: `class_universe <- levels(ml_dfm$y)` derived
  once per site; per fold, `fold_roc <- <roc_object>[[j]]$svm.roc_object`;
  `out[j] <- if (cls %in% names(fold_roc)) fold_roc[[cls]]$auc else
  NA_real_`. Grep-verified zero positional sites remain. The existing
  first-successful-fold naming loops are untouched; after each
  `names(...) <- ..._cv_names` assignment a one-line NOTE is cat'ed into the
  results file when the fold names differ from the universe. Single-call paths
  (`rbioClass_svm_roc_auc`, `rbioClass_svm_cv_roc_auc`) untouched.
- **B-N6 (D7):** `dat_transform.R` `group_aware_svm_cv` classification branch:
  `factor(tr_i$y, levels = levels(y))` → `factor(tr_i$y)`. The `git diff` for
  the file is exactly this one line; the regression branch (`is_reg` → bare
  `tr_i$y`) is byte-identical, so RG1-RG3 are unaffected by construction and
  will run in the final acceptance gate (not run here, per task scope).

Verification:

- `parse()` clean on all five touched R files.
- Extraction-logic simulation (disposable): a 4-fold synthetic roc-object set
  with one reduced (`B,C`) fold yields A/B/C slot vectors with the NA landing
  in the correct class slot and `stopifnot` on exact per-class vectors — pass.
- **GC3 blocked, then repaired (D-12) — see below.** Re-recorded RED on the
  pre-2e tree (2e diff stashed by pathspec, `git diff` before/after
  `cmp`-verified byte-identical): run exit=0 (no crash), harness verdict
  `GC FAIL GC3: class A (perfectly separable) AUC(mean)=0.8516 < 0.95: the
  ~1.0 AUC landed under the wrong class label` — the positional-scramble
  assertion. GREEN with 2e applied (same data/config, fresh OUT):
  `GC PASS GC3`; per-class AUC(mean): **A = 1.0** (≥ 0.95), **B = 0.674**,
  **C = 0.682** (both < 0.95). Harness assertions unchanged.
- **Guard set (2e tree, fresh OUTs under `/tmp/p2_2e/`):** T1 exit=0 +
  `verify_transform_fit.R` PASS (training-only fit, 128/160 rows recovered);
  T2 exit=0 + verify PASS (whole-dataset fit, 160/160); G1 exit=0 (nested-CV
  AUC(mean) 0.65 = the gated baseline value; final-CV 0.95, fold-draw
  variance as already observed and recorded in the 2a addendum — not gated);
  G2 exit=0 (final-CV AUC(mean) 0.775 = the post-2a baseline value).
  B-N6 did not perturb any of them, as §4.6 predicted.

**D-12 record (GC3 canary-data repair; orchestrator-approved 2026-12-17,
mirroring the D-9 GC2 pattern).** During 2e verification GC3 failed with a
NEW failure mode unrelated to M-F3/B-N6: `Error in r$acc : $ operator is
invalid for atomic vectors` inside `rbioClass_svm → svm_mc.default →
.svm_mc_cross_validate → vapply`, preceded by `mclapply: scheduled core 2
encountered error in user code`. Root cause (verified by stash-test on the
pre-2e tree and standalone reproduction): **e1071mc package defect** — with
GC3's 15 sampleid groups and `svm_cross_k=8`, the group-aware internal CV
(activated for the final-model fit by 2a's `sampleIds` + D8 `n_cores ≥ 2`
force) leaves an EMPTY test fold in ~35% of draws (0/500 at k ≤ 6; 0/1000 at
30 groups); `one.fold` on an empty fold calls `predict.svm` on 0 rows →
`'names' attribute [2] must be the same length as the vector [0]` →
mclapply corrupts the result → hard stop before `save()`. Per the roadmap's
dependency rule the defect was recorded, not hacked around in repo code.
Repair (data-only, `config_gc3` and `run_canaries.sh` byte-identical):
new block 9 in `make_canaries.R` (dedicated seed 20261219; blocks 5-8 draws
untouched, full re-run verified only `canary_gc3.csv` changes) regenerates
`canary_gc3.csv` with the group count raised 15 → 30 (A=4, B=13, C=13
subjects × 2 rows = 60 rows; same separable-A design). Search documented:
(a) k=8→6 on the old data removed the crash (0/500) but ALSO removed the red
— the empirical pre-fix run passed the assertion (A=1.0/B=0.825/C=0.656)
because the surviving reduced fold dropped class C, and the recorded
Step-0 red path (C mean = NA without `na.rm`) is neutralized by batch 2d's
`na.rm = TRUE`; (b) k=4 was rejected pre-run by simulation (all test folds
cover every class → no reduced roc objects); (c) 30 groups at k=8 (original
design value) gives 0/1000 empty internal folds while preserving the red
STRUCTURALLY: 4 A subjects occupy 4 distinct test folds (rep_len), so
exactly 4 test folds always lack class A → those folds' roc objects reduce
to (B,C) → positional extraction files a noise-class AUC under A's label.
Residual risk (package follow-up bullet added to §8): real user runs with
repeated sampleids whose unique-group count is of the same order as
`svm_cross_k` (e.g. 15 groups, k=8-10 defaults) can still hit this e1071mc
empty-fold crash until the package guards `one.fold` against empty test folds
or RBioFS avoids passing group-aware internal CV in that regime.

Deviation:

- **D-12 (numbering + canary-data repair):** the tasking suggested "D-10"
  for this record, but D-10/D-11 were already consumed by batch 2d (commit
  `4710453`), so numbering continues after the highest used (D-9 → D-10,
  D-11 → this is D-12) per the do-not-reuse rule. Content as above:
  e1071mc defect recorded (no repo-side workaround), `canary_gc3.csv`
  regenerated (data-only; assertions and configs unchanged), red baseline
  re-recorded as the positional-scramble failure on the pre-2e tree.

### 2026-12-17 — Batch 2f execution (post-fix tree, base 8b98228)

Scope: R-H5. Files: `ml_svm.R`, `cv_ml_svm.R` (one-line change each). Anchors
re-located by content: `ml_svm.R:199`, `cv_ml_svm.R:160` (the plan's `:156` had
shifted after 2a/2b/2c/2d/2e).

Code change: single-feature branch `svm_rf_selected_features` construction
`!names(ml_dfm) %in% "y"` → `!names(ml_dfm) %in% c("sampleid", "y")` in both
files, matching the nofs writers' Phase 1 wording (`ml_svm_nofs.R:141`,
`cv_ml_svm_nofs.R:144`). Nothing else touched.

Consumer audit (grep of every `svm_rf_selected_features` read in both files):

- `ml_svm.R`: :307-308 single-feature `svm_training`/`svm_test` drop
  `sampleid` directly (unaffected); :341 `feat_sel_cv` setdiffs
  `c("y","sampleid")` (unaffected); :621-622 PCA PC clamp now sees length 1
  (correct: previously counted `sampleid` as a "feature"; PC clamps to 1 and
  the block is tryCatch-guarded regardless — behavior improvement); :835 save
  list (the beneficiary field).
- `cv_ml_svm.R`: :281 single-feature `final_svm_data` bypasses the field;
  :309 setdiff (unaffected); :578-579 PCA clamp (same as above); :693
  unconditional `svm_training <- ml_dfm[, c("y", svm_rf_selected_features)]` —
  pre-fix the single-feature value wrongly included `sampleid`; post-fix it is
  `y` + the feature only. `svm_training` is used nowhere else (save list only;
  grep across `R_files/` and `*.sh` confirms no consumer reads it from this
  model); :696 save list.
- `pred_classif.R:68` membership check: the intended beneficiary (pre-fix
  `sampleid` could never match `names(raw_sample_dfm)[-1]` → `feature_error`).

Verification:

- `parse()` clean on both files.
- **GC4a GREEN** (frozen trimmed harness, REPO pinned per D-6,
  `/tmp/p2_2f/gc4/`): `-l` single-feature run `exit=0`, RData present.
- **GC4b GREEN:** FS single-feature run `exit=0`,
  `canary_single_feature_final_svm_model.Rdata` present, loaded
  `svm_rf_selected_features` = `F_sig` (sampleid excluded). Red→green
  transition: Step-0 red `svm_rf_selected_features includes sampleid:
  sampleid,F_sig`; 2d re-confirmed red on the assertion only. Harness exit 0,
  "All GC canaries passed."; zero `fs_failure`/`conflicting_sampleid` strings
  in stdout log or results txt.

**New finding N-2f-1 (Medium) — single-feature prediction still fails
downstream of the membership gate; NOT fixed here (stop-and-report).** The
manual train→predict (`/tmp/p2_2f/`, regular FS train `exit=0`, model RData
present; no single-feature predict scenario exists in
`run_predict_smoke.sh` — P4 trains only): `predict_class.sh` now passes
`pred_classif.R:68` (no `feature_error` — the 2f fix works as designed) but
dies at :73 `rownames(x) <- raw_sample_dfm$sampleid` with "attempt to set
'rownames' on an object with no dimensions": the `:72` subset
`raw_sample_dfm[, names(raw_sample_dfm) %in% svm_rf_selected_features]` drops
to a vector for a single feature (no `drop = FALSE`). This was masked pre-fix
by the `feature_error` exit. A repo one-token fix is NOT sufficient: the
prediction loop then slices `x[i, ]` (drops again) and
`rbioClass_svm_predict` hard-stops on `ncol(newdata) != ncol(object$inputX)`
(package body verified; `ncol(vector)` is NULL) — the assessment's own R-H5
note ("`rbioClass_svm_predict`'s `ncol` check would fail anyway") anticipated
this. Single-feature prediction needs a dedicated fix (repo `drop = FALSE` at
:72 and :88 + package-side single-column tolerance, or a matrix wrapper);
recorded for the orchestrator, not expanded into 2f (staging scope was the
two R files; touching `pred_classif.R` was out).

Deviation:

- **D-13 (2f verification item, stop-and-report):** the tasking's step-3
  predict item assumed a single-feature FS predict run would succeed after the
  fix. It does not — see N-2f-1. Per the prompt ("if none exists, do the
  manual train→predict once under /tmp/p2_2f/ and record it"), the run was
  executed and the failure recorded above instead of expanding scope into
  `pred_classif.R`/the package. GC4b's own assertions (exit 0, RData present,
  field excludes `sampleid`) are green and unweakened.

### 2026-12-17 — Batch 2g execution (post-fix tree, base b0ab590)

Scope: B-N11 per D6. Files: `ml_svm.R`, `ml_svm_nofs.R`, `cv_ml_svm.R`,
`cv_ml_svm_nofs.R` (seed guard) + `config_template_for_classification:6` and
`config_template_for_classification_connectivity:6` (comment). Anchors
re-located by content: the four `if (CONFIG_LIST$RANDOM_STATE)` sites were at
`ml_svm.R:118`, `ml_svm_nofs.R:119`, `cv_ml_svm.R:117`,
`cv_ml_svm_nofs.R:118` (the plan's `:119-121` numbers had shifted).

Code change: all four sites now read

```r
# 0 is a legal seed; NA (non-numeric input) means unseeded
if (!is.na(CONFIG_LIST$RANDOM_STATE)) {
  set.seed(CONFIG_LIST$RANDOM_STATE)
}
```

(existing `set.seed(CONFIG_LIST$RANDOM_STATE)` call form kept; section-header
comments untouched). This also removes the latent `if (NA)` hard error for
non-numeric `random_state` input (`as.numeric()` → NA). Both classification
template comments now read `random_state=1 # any integer (0 is a valid seed);
empty/non-numeric = unseeded`. The two regression templates untouched
(out of scope).

Verification:

- `parse()` clean on all four R files; diff is 2 added/1 changed line per R
  file + 1 comment line per template.
- **GC5 GREEN** (frozen trimmed harness, REPO pinned per D-6,
  `/tmp/p2_2g/gc5/`): two `random_state=0` runs both `exit=0`; model RData
  **byte-identical** (`cmp` clean); results-txt `AUC(mean)` lines identical
  (TC/HC 0.7347); harness's loaded-object `all.equal` check
  (`svm_m`/`final_cv_auc`/`dat_transform_param`) passed. Red→green
  transition: Step-0 red — two `random_state=0` runs unseeded (AUC spread
  0.667 vs 0.807), RData not byte-identical.
- **Garbage `random_state`** (disposable `/tmp` config copy,
  `random_state=not_a_number`; no repo file touched; `-l` run on
  `canary_group.csv`, `/tmp/p2_2g/garbage/`): **no `missing value where
  TRUE/FALSE needed` error from any of the four fixed sites** — the ML step
  completed unseeded and saved
  `nofs_canary_group_final_svm_model.Rdata`. But the pipeline as a whole
  still exited 1: the downstream PLS-DA step crashed (see N-2g-1 below).
- **Full GC1-GC7 suite re-run** (frozen full-GC harness,
  `/tmp/p2_2g/fullgc/`): harness exit 0, "All GC canaries passed." —
  GC1 GC2 GC3 GC4a GC4b GC5 GC6 GC7 all PASS (GC6/GC7 green = intentional
  nonzero exits with banners). GC5 re-confirmed byte-identical inside the
  full run. No batch regression.

**SHAP-NA finding (tasking item 3, answered empirically):** the SHAP call
(`ml_svm.R:~597`, nofs/cv twins) passes
`randomState = CONFIG_LIST$RANDOM_STATE` to
`rbioClass_svm_shap_aggregated`. The installed package does **NOT** tolerate
NA: its body opens with `if (randomState == 0) randomState <- NULL`, and
`NA == 0` → `if (NA)` → error. Observed in the garbage run: results txt line
"Error in if (randomState == 0) randomState <- NULL: missing value where
TRUE/FALSE needed" — contained by the repo's existing tryCatch around the
call (message cat'ed into the results txt, run continues, model saved). Per
the tasking's rule, the old behavior for that call is kept unchanged (no
clamping, no scope expansion). Side note for the record: with
`random_state=0` the package converts 0 → NULL, i.e. SHAP's internal RNG is
unseeded even though the repo now seeds 0 — a package-side convention
conflict with D6, SHAP-only (SHAP output feeds neither the model RData nor
the results-txt AUC lines GC5 gates); record for the RBioFS follow-up list.

**New finding N-2g-1 (Medium) — same falsy-zero pattern outside the four
2g sites; classification PLS-DA validation scripts crash on NA seeds.**
`plsda_val_svm.R:99` and `cv_plsda_val_svm.R:100` carry the identical
`if (RANDOM_STATE) { set.seed(RANDOM_STATE) }` pattern. With a non-numeric
(or empty) `random_state`, `RANDOM_STATE <- as.numeric(...)` is NA and the
PLS-DA R script dies with "Error in if (RANDOM_STATE) { : argument is not
interpretable as logical" (observed: garbage run,
`LOG/processing_R_log_17-Dec-2026.log`) → no PLS-DA model file →
`train_class.sh` exits 1 at the "Final PLS-DA model file not found" check.
So D6's "garbage input completes unseeded" promise holds for the four ML
scripts but NOT end-to-end for the default pipeline (PLS-DA validation runs
by default, `plsda_validation="CV"`). Not fixed here: §4.8 names exactly
four R files and the 2g staging scope is those four + the two templates;
the PLS-DA pair was in neither the fix list nor the regression-backlog note.
Same one-line fix applies; flagged for the orchestrator.

Backlog item (per tasking, regression track): the falsy-zero pattern also
exists at `reg_ml_svm.R:103`, `reg_ml_svm_nofs.R:103`, `cv_reg_ml_svm.R:103`,
`cv_reg_ml_svm_nofs.R:103`, `reg_plsr_val_svm.R:99`, `cv_reg_plsr_val_svm.R:99`
(current line numbers; the plan's `:104` had shifted), plus the two untouched
regression template comments (`config_template_for_reg:6`,
`config_template_for_reg_connectivity:6`). Regression is out of Phase 2 scope.

Deviations: none in code. One verification-item caveat recorded above: the
garbage-`random_state` end-to-end "run completes" clause fails downstream at
`plsda_val_svm.R:99` (N-2g-1, out of the four designated sites); the four
fixed sites themselves behave exactly as D6 specifies.

_Pending. Record per-batch verification output, deviations (numbered D-n with justification), red baselines, and new findings here, per the Phase 1 document's §9 pattern._

### 2026-12-17 — Phase 2 acceptance gate

Verification-only gate run on the FINAL tree (branch nightly, HEAD `8df40c4`,
code files confirmed byte-identical to HEAD before launch; nothing committed,
nothing pushed). Execution followed the §10 Step-0 techniques: frozen copies of
`run_canaries.sh` (GC + legacy slices A/B/C) and `run_predict_smoke.sh` with
REPO pinned per D-6, fresh OUT dirs under `/tmp/p2_gate/`, all long jobs
launched detached with DONE markers (the legacy suite and P3 exceed the 1 h
background cap). `run_canaries.sh` itself was never edited while executing.

Per-check verdicts:

| # | Gate check (plan §6) | Verdict | Evidence |
|---|---|---|---|
| 1 | `bash -n train_class.sh connectivity_ml.sh`; `parse()` on ml_svm.R, ml_svm_nofs.R, cv_ml_svm.R, cv_ml_svm_nofs.R, dat_transform.R, pred_classif.R | PASS | both `bash -n` clean; all 6 files PARSE_OK |
| 2 | GC1-GC7 full suite on the final tree | PASS | 8/8 `GC PASS` (GC1 GC2 GC3 GC4a GC4b GC5 GC6 GC7; GC6/GC7 green = intentional nonzero exits with banners), "All GC canaries passed.", harness exit 0, OUT `/tmp/p2_gate/gc` |
| 3 | Legacy suite G1, G2, T1, T2, U1, RG1-RG3 + verify ×2 | PASS | all 8 runs exit=0; verify T1 PASS (TRAINING-ONLY fit, 128/160 rows), verify T2 PASS (WHOLE-DATASET fit, 160/160); OUT `/tmp/p2_gate/legacy{A,B,C}` |
| 4 | Predict smoke P0-P5 | PASS | P1 PASS, P2 PASS, P4 PASS, P5 PASS, P0 PASS (one harness run) + P3 PASS (detached, harness exit 0) — 6/6 |
| 5 | Full regular FS run + full nofs CV-only run on canary_group.csv incl. prediction smoke | PASS | FS side cited: P1 (regular FS train on canary_group.csv → predict, PASS) and GC1 (fresh regular FS run, exit 0 + model RData). nofs CV-only executed manually: `train_class.sh -l -x` exit=0 (26m12s), `cv_only_nofs_canary_group_final_svm_model.Rdata` present, Final CV TC/HC AUC(mean) 0.8/0.8; then `predict_class.sh` on a unique-subjectid 3-row subset of the same data: exit=0, `data_subset.csv` + 3 classification PDFs (`/tmp/p2_gate/nofs_cvonly`) |
| 6 | Wording-drift review of `git diff 07f5f67..HEAD -- R_files/` | PASS with two report-only items | see drift list below |

Numbers vs the Step 0 / Phase 1 baselines:

- **RG (the no-drift expectation): met exactly.** RG1 final-CV RMSE 1.1603
  (sd 0.2791), RG2 1.1110 (sd 0.3211), RG3 1.2044 (sd 0.2216) — **bit-identical**
  to the recorded baselines 1.1603/1.1110/1.2044; all three print
  "Group-aware CV folds: ON (sampleid-level)". Expected: the regression branch
  of `dat_transform.R` is byte-identical.
- **U1:** nested-CV AUC(mean) 0.9109375 (baseline 0.911 — match); final-CV
  AUC(mean) **0.934375 vs baseline 0.9328 (+0.0016 drift)**. Mechanism: 2a
  adds `sampleIds` + the D8 `n_cores >= 2` force to the CV-only final-model
  fit, changing RNG consumption, so `make_cv_folds` draws different folds —
  the same fold-draw variance mechanism recorded for G1 (0.775 → 0.95) in the
  2a addendum. Honesty conditions hold (nested at the 0.8-0.9 signal level;
  selected features F_sig2-F_sig8 + F_nz23, F_subj NOT selected).
- **G1** (gated metric = nested AUC): 0.65 = baseline 0.65. Final-CV 0.95
  (the already-recorded fold-draw variance value, not gated).
- **G2:** final-CV 0.775 = the post-2a baseline (pre-fix was 0.875; M-F1
  group-aware tuning consequence, recorded in the 2a addendum).
- **T1:** final-CV 0.8421875 vs Step-0 0.880 (−0.038); **T2:** 0.7953125 vs
  0.858 (−0.063). Both are regular/CV-only `-l` runs whose final-model fit
  gained `sampleIds` + D8 force in 2a (repeated sampleids present), i.e. the
  same expected model-change mechanism as G2's 0.875 → 0.775; the gated T1/T2
  metric is the transform-fit verification, which passes for both. Recorded,
  not defects.
- Gate runtime totals (wall, 7 concurrent detached jobs on 12 cores, launched
  ~17:52): GC suite ~30 min; legacy slice A (G1+G2+T1) ~60 min, slice B
  (T2+U1) ~60 min, slice C (RG1-3) ~65 min; smoke P1+P2+P4+P5+P0 ~50 min;
  P3 ~110 min (train alone 1h26m15s); nofs CV-only train 26m12s + predict.
  Full gate wall time ~1 h 50 min, within the expected ~1.5-2 h budget.

Wording-drift review (check 6; every `cat`/`print` string change in the diff):

Allowed per gate item 5 (confirmed present, nothing more):

- B-N5/D3/D4 warning lines: the two "WARNING: repeated sampleids detected ..."
  lines before each `rbioClass_svm_perm` call in all four ML scripts.
- Missing-iteration AUC notes: the "NOTE: CV fold ROC class names (...) differ
  from the full-data class universe (...)" line at all six extraction sites.
- Class-label corrections: name-based extraction; the
  `AUC(mean):`/`AUC(SD):` format strings are character-identical, only the
  values are now label-correct.
- Sentinel plumbing: `sink()` before `cat(ERROR_FLAG)` in ml_svm.R /
  cv_ml_svm.R (+ extended comments); fs_failure hint text and template
  comments live outside `R_files/` (shell/config diffs, allowed).

Report-only items beyond the allowed list (do not fix, per task rules):

1. **New results-txt wording (R-M3 handler):** both nofs scripts gain
   `cat("ROC-AUC results display generated error(s)\n\tRef error message: ...")`
   in the new ROC-block tryCatch handler. Fires only when the ROC block
   throws; not in the gate's allowed list (batch 2d, R-M3).
2. **AUC-line content semantics (na.rm):** all ten `AUC(mean)`/`AUC(SD)` lines
   gain `na.rm = TRUE`. Format strings unchanged, but with a missing fold the
   printed value changes from `NA` to a number computed over the non-NA folds
   — an output-content change related to (but distinct from) the allowed
   missing-iteration notes (batch 2d, na.rm sweep).

No other results-file wording, section header, or output-format change exists
in the `07f5f67..HEAD` R_files diff (the only removed `cat` lines are the ten
AUC lines above; pre-existing "ERROR: svm_m_cv_svm_cv_roc_auc[[j]] not
found", "WARNING: final_cv_auc[[i]] is missing ..." and all
`------ ... ------` headers are untouched).

Deferred findings reminder for the record (from the 2f/2g addenda, unchanged
by this gate):

- **N-2f-1 (Medium):** single-feature prediction still fails downstream of the
  membership gate — `pred_classif.R:72` subset drops to a vector (no
  `drop = FALSE`), `rownames(x) <-` dies, and `rbioClass_svm_predict`'s
  `ncol` check would fail anyway; needs a dedicated repo + package fix.
- **N-2g-1 (Medium):** the falsy-zero seed pattern also exists at
  `plsda_val_svm.R:99` / `cv_plsda_val_svm.R:100`; a garbage `random_state`
  crashes PLS-DA validation end-to-end despite the four fixed 2g sites.

Gate outcome: **PASS on all six checks** (check 6 with two report-only drift
items). No fixes attempted, nothing committed or pushed; the only repo-file
change made by this gate run is this §10 append.