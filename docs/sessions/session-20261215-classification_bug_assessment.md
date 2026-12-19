# Session 2026-12-15 — Classification module bug assessment (NO fixes applied)

## Metadata

- **Date:** 2026-12-15
- **Scope:** classification module only — 4 shell entry points (`train_class.sh`, `predict_class.sh`, `connectivity_ml.sh`, `connectivity_predict.sh`), shared shell layer (`zzz`, `scripts/`, `src/`), and classification R files (`input_dat_process*.R`, `univariate*.R`, `ml_svm*.R`, `cv_ml_svm*.R`, `plsda_val_svm.R`, `cv_plsda_val_svm.R`, `pred_*.R`, `dat_transform.R`). Regression files, `z_legacy/`, `experimental.R`, `test*.R` excluded.
- **Method:** three sequential subagent reviews (read-only), plus direct maintainer verification of key claims:
  1. `code-reviewer` — shell/config layer (22 findings: 1C/2H/9M/10L; L8 later upgraded to Critical by direct verification → S-C2).
  2. `code-reviewer` — classification R layer (36 findings: 1C/6H/17M/12L).
  3. Methodology/leakage pass against the AGENTS.md contract, with **installed RBioFS source read** for every function the claims depend on (11 findings M-F1..M-F11). Note: the configured `methodologist`/`skeptic` subagent models were unavailable ("Model unavailable: ollama/qwen3.8:27b-mxfp8"), so this ran via the `general` agent.
  4. Dedicated `methodologist` rerun after the subagent-model fix (2026-12-15, later same day): independently verified/refuted M-F1..M-F11 and added 5 new findings; contested claims adjudicated by the maintainer. See **§9 (Addendum)** — it supersedes severities where noted.
- **Outcome:** bug report only. **No source files were modified.** ~64 unique findings after deduplication (dedup map in §6); **~69 after the §9 rerun** (updated counts in §9.4).

## Executive summary

| Severity | Unique count | Headline items |
|---|---|---|
| Critical | 3 | S-C2: `pred_config_init.sh:18` hard syntax error → **both prediction pipelines die at source time**; S-C1: `PREDICTION/`+`PREDICTION_LOG/` never created; R-C1: nofs models lack `svm_rf_selected_features` → prediction crashes and the shell reports false success |
| High | 11 | S-H1: literal `"MODEL_FILE"` passed to R; R-H1: `setwd(RES_OUT_DIR)` + root-relative paths break the default `-o` flow end-to-end; M-F1: final-model `rbioClass_svm()` calls omit `sampleIds` (tuning / internal-CV accuracy / permutation test not group-aware); M-F2: regular-mode nested CV runs on whole-train-transformed data, contradicting the "screening on raw `_2D.csv`" contract |
| Medium | 28 | dead sentinel branches, silent transform fallbacks, positional per-class AUC mislabeling (M-F3), inverted `adjCV` switch (M-F4), non-group-aware PLS-DA segments (M-F6), paths with spaces, macOS `getent`, config override surface |
| Low | 22 | help-text errors, typos, dead code, cosmetic message routing, contract/message mismatches |

*Counts above are pre-rerun. The dedicated `methodologist` rerun (§9) added B-N3 (High), B-N5/B-N6 (Medium), B-N7/B-N11 (Low), downgraded M-F4 to Low, and refuted its own B-N1 claim — updated totals: 3 Critical, 12 High, 30 Medium, 24 Low, ~69 unique.*

**Big picture:** the training path (CV-only nested CV, transform split/persist/apply, in-fold univariate screening) is genuinely leak-free per the methodology pass (§7). The **prediction path is currently non-functional** for three independent reasons (S-C2, S-C1, R-C1). The biggest *silent correctness* risks in training are M-F1 (non-group-aware final model + permutation) and M-F2 (regular-mode nested CV transform contract violation), followed by the silent AUC mislabeling (M-F3) and inverted `adjCV` (M-F4).

---

## 1. Shell / config layer findings (review 1)

Baseline confirmations from this review: no 0/1 flag-polarity inversions in any classification path; `-k` correctly warns and aliases to `-u` (`sys_init_class_2d.sh:120-132`, `sys_init_class_conn.sh:183-195`).

### S-C1 (Critical, confirmed) — `PREDICTION/` and `PREDICTION_LOG/` are never created

- `scripts/sys_check.sh:30-31` creates only `LOG/` and `OUTPUT/`, but `predict_class.sh:33-38,57,73` and `connectivity_predict.sh:32-37,59,76` redirect into `${OUT_DIR}/PREDICTION_LOG/` and pass `${OUT_DIR}/PREDICTION` to R; neither `pred_dat_process*.R` nor `pred_classif.R` creates them (`setwd(RES_OUT_DIR)` at `pred_dat_process_2d.R:36`, `pred_classif.R:46`).
- Effect: redirection fails, `r_var` empty, run dies at `check_file` with a misleading "data file not found". Works only with manually pre-created dirs. AGENTS.md documents these as script-created outputs.
- Trigger: prediction on a clean checkout or any fresh `-o` dir.

### S-C2 (Critical, confirmed by maintainer — upgraded from L8) — `pred_config_init.sh` has a hard syntax error; both prediction scripts die at source time

- `scripts/pred_config_init.sh:18` ends with backslash + **space** before the newline (`if [[ -z $cpu_cluster \ `), breaking the line continuation. Verified directly: `bash -n scripts/pred_config_init.sh` → `syntax error in conditional expression: unexpected token '\ '`, exit 2; `od -c` confirms `\` + `space` + `\n`. Introduced in commit `c9f516d` (2026-06-26).
- `predict_class.sh:28` and `connectivity_predict.sh:27` source this file **unconditionally**, so both prediction pipelines abort at source time regardless of S-C1/S-H1.
- Note: line 19's continuation (`|| -z $probability_method \`) is clean.

### S-H1 (High, confirmed) — `connectivity_predict.sh:35` passes the literal string `"MODEL_FILE"` (missing `$`)

- Compare correct `predict_class.sh:36`: `"$MODEL_FILE"`. R receives the 5-char string; `load("MODEL_FILE")` in `pred_dat_process.R` fails; no `_2D.csv` written; `dat_transform_param` never applied. Every conn-predict invocation is broken (independent of S-C2).

### S-H2 (High, confirmed) — conn predict `-a` is effectively mandatory but never validated

- `scripts/sys_init_pred_class_conn.sh:22-24` initializes only IFLAG/SFLAG/BFLAG; `mand_flag_check` omits AFLAG, though `:106` sets `AFLAG=0` and the parser requires `-a` (`.mat` + annotation, enforced at `:80`). Omitting `-a` passes `""` into `pred_dat_process.R` → opaque deep R failure. Dead `AFLAG` variable; interacts with S-M2 (help text doesn't document `-a`).

### S-M1 (Medium, confirmed) — `predict_class.sh`: sentinel checks run BEFORE assignment

- `predict_class.sh:41-48`: `if [ "$nsamples_to_pred" == "none_existent" ]` at :41, but the assignment from R's stdout is at :48. The `none_existent`/`unequal_length` branches are dead; failures surface later as generic file-not-found. Contrast: `train_class.sh:43-56` extracts before testing.
- Trigger: `predict_class.sh -i new.csv -s wrong_column -b model.Rdata`.

### S-M2 (Medium, confirmed) — `connectivity_predict.sh`: same check-before-assign bug + the two prediction help files are swapped

- `connectivity_predict.sh:40-49`: `$mat_dim` tested at :40, assigned at :49; :47 echoes the pre-assignment (empty) value. Help swap: `src/help_var_pred_class_2d` documents `./connectivity_predict.sh`, `-i .mat`, and `-a` (belongs to conn); `src/help_var_pred_class_conn` documents 2D CSV and omits `-a`. `predict_class.sh -a` → "Invalid option" (`getopts ":p:i:s:b:m:o:"`).

### S-M3 (Medium, confirmed) — unquoted `$OPTARG` in every `path_resolve` call; `path_resolve` itself unquoted

- `src/utils:53-58` (`echo $(expand_path $1)`); call sites across all four sys_init files (e.g. `sys_init_class_2d.sh:75,102,112`). Any flag value containing a space word-splits. Trigger: `-i "my data.csv"`, `-o "my results"`.

### S-M4 (Medium, confirmed) — `check_dependency`: `[ $UNAMESTR=="Darwin" ]` missing spaces → condition always true

- `src/utils:67,71,73,80` (reached via `integrity_check`, `utils:143`). Single-argument test on a non-empty literal → always true; Linux branch dead; inside the macOS branch `hash homebrew` never matches (binary is `brew`) and `brew tap homeberw/science` is misspelled. Trigger: any entry script on a machine without `Rscript`.

### S-M5 (Medium, confirmed — design risk) — user config is `source`d after flag parsing and can silently override program variables; sourcing an untrusted config = arbitrary code execution

- `scripts/config_init.sh:13`, `scripts/pred_config_init.sh:14`; completeness check (`config_init.sh:17-51`) covers only ML/plot variables. A config setting `OUT_DIR`, `PSETTING`, `XFLAG`, `LFLAG`, `UFLAG`, `CVUNI`, `SAMPLE_ID`, or `CONF_CHECK=1` is honored silently (`CONF_CHECK=1` resets all ML vars, discarding the user's file at `config_init.sh:59`).

### S-M6 (Medium, confirmed) — `MAT_FILENAME_WO_EXT="${MAT_FILENAME%%.*}"` truncates at the FIRST dot

- `sys_init_class_2d.sh:86`, `sys_init_class_conn.sh:89`, `sys_init_pred_class_2d.sh:84`, `sys_init_pred_class_conn.sh:84`. `a.v1.csv` and `a.v2.csv` both reduce to base `a` → silent overwrite of `_2D.csv`/model files in a shared `-o` dir. (`${MAT_FILENAME%.csv}` would be correct.)

### S-M7 (Medium, confirmed) — `expand_path` uses `getent`, absent on macOS

- `src/utils:38`; `path_resolve` (`utils:54`) routes any string containing `~`. On macOS `homedir` ends up empty → `~user/data.mat` becomes `/data.mat`; also a literal `my~data.csv` skips absolutization. macOS is an explicit platform target (`global_var:13`).

### S-M8 (Medium, confirmed) — `merge_rdata` never checks the R exit status; always prints "Done!"

- `src/utils:292-317`. On merge failure the model lacks `dat_transform_param`, and `pred_dat_process_2d.R:60` / `pred_dat_process.R:80` then **silently skip** the transform (see R-M14/M-F10) → inconsistent predictions with no error anywhere.

### S-M9 (Medium, confirmed) — `fs_failure` sentinel never reaches the shell; the dedicated error `case` branches are dead code

- R emits `cat(error_flag); quit()` **inside an active `sink()`**: `cv_ml_svm.R:147` (sink), `:184-188` (handler), `:193-196` (sentinel; sink closes only at :202); same pattern `ml_svm.R:190,228-233,238-239`. The sentinel lands in `*_svm_results.txt`, not stdout, and `quit()` exits 0, so `case "$rscript_display" in fs_failure)` (`train_class.sh:220-227`, `connectivity_ml.sh:243-250`) can never match and no exit-status check catches it either. Failure surfaces only as the generic `check_file` message; the actionable hint ("try a larger uni_alpha ...") is buried in the results txt. Contrast: the `conflicting_sampleid` sentinel in `ml_svm.R:137-145` is cat'ed before any sink, so `train_class.sh:228-234` is live.

### S-L1..S-L10 (Low)

- **S-L1:** `-h`/`--help`/`-v` only work as the first argument (e.g. `sys_init_class_2d.sh:41-54`); elsewhere getopts reports "Invalid option".
- **S-L2:** `-b` error messages say `-l` and contain typo "SMV" (`sys_init_pred_class_2d.sh:100,106`; `sys_init_pred_class_conn.sh:121,127`).
- **S-L3:** positional args silently ignored; `POSITIONAL` never populated; no `shift $((OPTIND-1))` anywhere.
- **S-L4:** `-p` unvalidated (`CORES=$OPTARG`); `-p abc` → NA in R; `-p 0` reaches `makeCluster(0)` (`pred_classif.R:71`).
- **S-L5:** dead/unused vars and one-sided exit checks: `OFLAG=0` never read; `sys_check.sh:50` and `utils:161` only catch exit status 1; `utils:200` joins missing vars with `,` not `", "`.
- **S-L6:** `train_class.sh:141`, `connectivity_ml.sh:164` advertise `_w_prior.csv`, which the leakage audit removed from the pipeline; the file is never written.
- **S-L7:** `connectivity_ml.sh:243-254` error handling diverges from `train_class.sh`: truncated "See" message; no `conflicting_sampleid` branch; `fs_failure` checked without the `LFLAG` guard.
- **S-L8:** → upgraded to **S-C2** above.
- **S-L9:** cosmetic/dead code: `pred_config_init.sh:58` tests vars never set in the pred flow; empty `Config file:` echo when no `-m` (`config_init.sh:9`, `pred_config_init.sh:9`); pred_classif header written to `LOG/` while neighbors use `PREDICTION_LOG/` (`predict_class.sh:71`, `connectivity_predict.sh:74`); `connectivity_predict.sh:9,13` sources `src/utils` twice before `zzz`; typos "Progream"/"direcotry"/"Copnstructing".
- **S-L10:** `-o` with a nonexistent dir silently falls back to `.` with a warning sent to stdout (all four sys_init files, e.g. `sys_init_class_2d.sh:113-118`); combined with S-C1, fresh output dirs can never be used, risking overwrites in cwd.

---

## 2. Classification R layer findings (review 2)

### R-C1 (Critical, confirmed) — nofs models lack `svm_rf_selected_features`; prediction crashes and the shell reports false success

- `pred_classif.R:55` references `svm_rf_selected_features` unconditionally after `load(MODEL_FILE)`, but neither nofs writer saves it: `ml_svm_nofs.R:412-415` and `cv_ml_svm_nofs.R:333-336` save lists omit it. Any `-l`-trained model (`nofs_*` / `cv_only_nofs_*`) → "object not found" hard error in R.
- Worse: the error goes to stderr, **stdout is empty**, so the `feature_error` check at `predict_class.sh:87` doesn't match and the shell prints "Pie charts depicting results saved to the PREDICTION folder" and exits 0 despite producing nothing (`data_subset.csv` is never checked either).
- Trigger: `train_class.sh -l ...` then `predict_class.sh -b nofs_..._final_svm_model.Rdata` (and the connectivity equivalents).

### R-H1 (High, confirmed) — `setwd(RES_OUT_DIR)` then root-relative path reuse: the default `-o` flow breaks every stage after input processing

- `OUT_DIR` defaults to `.` and stays relative; after `setwd(RES_OUT_DIR)` (`ml_svm.R:127`, `ml_svm_nofs.R:128`, `cv_ml_svm.R:127`, `cv_ml_svm_nofs.R:127`, `univariate*.R:92-98`, `pred_*.R:36-46`, `pred_classif.R:46`), reading root-relative `DAT_FILE` (`./OUTPUT/x_2D.csv`) resolves to `OUTPUT/OUTPUT/...` and writes with `paste0(RES_OUT_DIR, "/", ...)` double the prefix. Input-processing scripts are immune (bare filenames after `setwd`), so failure first appears at the univariate step and cascades. Locations: `univariate.R:95,98,376`; `univariate_2d.R:92,95,358`; `ml_svm.R:127,130,175`; `pred_dat_process.R:38,89`; `pred_dat_process_2d.R:36,69`; `pred_classif.R:46,67`.
- Trigger: any run without `-o`, or `-o` pointing to a not-yet-existing directory.

### R-H2 (High, confirmed) — `cv_ml_svm.R` single-feature mode: `svm_nested_cv_fs` never created → crash before model save

- `cv_ml_svm.R:149-152` single-feature branch defines no inits; `:619` calls `rbioUtil_fscount_plot(svm_nested_cv_fs, ...)` on a nonexistent object; even past that, `save()` at `:627-634` fails on missing `rffs_nested_cv_auc`/`final_cv_auc`/`svm_m_training_svm_roc_auc`. The twin `ml_svm.R:196-202` initializes all of these explicitly. Model RData never written.
- Trigger: single-feature `_2D.csv`, CV-only (`-x`), FS mode.

### R-H3 (High, confirmed) — `dat_transform_param` undefined when both transform flags are FALSE → `save()` failure, model lost (cv scripts only)

- `cv_ml_svm.R:248-253,631` and `cv_ml_svm_nofs.R:145-150,334`: the param is only assigned inside `if (isTRUE(tr$minmax) || isTRUE(tr$zscore))`, but `save()` lists it unconditionally. Regular-mode twins are safe because `transform_train_test()` always returns a param (`dat_transform.R:80-83`).
- Trigger: `-x` training with a config setting `minmax_norm=FALSE` + `zscore_standardization=FALSE`.

### R-H4 (High, confirmed) — `out[j] <- NA` in nofs tryCatch handlers assigns locally → failed fold AUCs silently become 0

- `ml_svm_nofs.R:305-308`, `cv_ml_svm_nofs.R:251-254`: plain `<-` inside the handler creates a local binding; the global `out` (initialized to 0) keeps 0. Twins `ml_svm.R:469` / `cv_ml_svm.R:427` use `<<-` (fixed); the nofs twins were not. A missing fold AUC is reported as 0.0 and averaged into the headline CV mean/SD (nofs files also lack the `na.rm=TRUE` that `ml_svm.R:497-498` has).
- Trigger: any fold whose `svm.roc_object[[i]]` is missing.

### R-H5 (High, confirmed) — single-feature FS models: `svm_rf_selected_features` includes `"sampleid"` → prediction always fails with `feature_error`

- `ml_svm.R:194`, `cv_ml_svm.R:151` build the list from `names(ml_dfm[, !names(ml_dfm) %in% "y"])`, keeping `sampleid`; `pred_classif.R:55` checks membership in `names(raw_sample_dfm)[-1]` (sampleid excluded) → can never match. Internal consumers paper over it (`ml_svm.R:320`), but the persisted field is wrong and `rbioClass_svm_predict`'s `ncol` check would fail anyway.
- Trigger: one-feature `_2D.csv`, FS mode, then predict.

### R-H6 (High, confirmed — upgraded from suspicion by review 3, which read the package source) — `ml_svm.R` single-feature mode calls `rbioUtil_fscount_plot(NULL)` before save

- `ml_svm.R:198` sets `svm_nested_cv_fs <- NULL` (to protect `save()`), but `:749` runs the plot **before** `save()` (:758) and `write.csv` (:756). RBioFS `rbioUtil_fscount_plot` starts with a class check that hard-stops on NULL (package source verified). Single-feature regular FS mode loses all outputs after full computation. See also M-F7.

### R-M1 (Medium, confirmed) — `load_dat_process_config` silently degrades to no-transform when the config file is missing

- `dat_transform.R:226-238`: missing file / failed `load()` → returns `list(minmax=FALSE, zscore=FALSE)` with no warning; combined with the doubled-path call pattern (`ml_svm.R:127→175` etc.), any naming mismatch silently trains an untransformed model while the config asked for minmax. (Dedup: = M-F9.)

### R-M2 (Medium, suspicion on harm / confirmed divergence) — `plsda_val_svm.R` pre-centers the whole training set; its CV twin passes raw

- `plsda_val_svm.R:110-111` (`center_scale(x)$centerX`) vs `cv_plsda_val_svm.R:111-116` (raw, with the "no whole-dataset pre-z-score" comment). Review 3 later showed per-segment center+z-score is invariant to affine pre-transforms, so leakage risk is low, but the twins diverge and `maxit` differs (200/200 vs 10000/200).

### R-M3 (Medium, confirmed) — nofs ML scripts: no tryCatch around the ROC block, no `na.rm`

- `ml_svm_nofs.R:269-365`, `cv_ml_svm_nofs.R:219-292`: ROC calls unguarded; an error exits R with the sink still open (partial `_svm_results.txt`), skipping `save()` (`ml_svm_nofs.R:412`, `cv_ml_svm_nofs.R:333`). `mean/sd` without `na.rm` at `:332-333`, `:278-279`.

### R-M4 (Medium, confirmed) — caught ROC errors leave save-list objects undefined → second-order crash at `save()`

- `ml_svm.R:435-527` handler only `cat`s; if the block errors before `rbioClass_svm_roc_auc(fileprefix="svm_m_training")` (:502) or before `final_cv_names` (:478-491), `save()` at :758-765 fails on missing names. Same in `cv_ml_svm.R` (:393-474 → :627). `cv_ml_svm.R:472` `rffs_nested_cv_auc <- NA` inside a handler is also a local assignment. (Dedup: = M-F8.)

### R-M5 (Medium, confirmed) — zero-variance columns → NaN/Inf in transform; conn input path does not drop constant columns

- `dat_transform.R:23,57`: division by `fmax-fmin = 0`, no guard, no clipping. `input_dat_process_2d.R:73-74` drops constant columns; `input_dat_process.R` (conn) does not, so a constant edge in the `.mat` reaches the transform.

### R-M6 (Medium, confirmed) — NA/NaN propagation gaps

- `dat_transform.R:18-19,28`: `min`/`max`/`colMeans` without `na.rm` → any train NA poisons all params. `input_dat_process.R:58` NA-checks only `GROUP_VAR` (readMat can yield feature NaN), while the 2D twin checks `complete.cases` (`input_dat_process_2d.R:42`).

### R-M7 (Medium → downgraded to latent by review 3) — per-fold accuracy uses factor `==`

- `dat_transform.R:196` `mean(pred == te_i$y)`: compares integer codes if levels are ordered differently. Review 3 traced the level-set alignment and could not construct a live trigger (every class retains ≥1 training row), so: latent hazard, safe fix is `as.character()` on both sides.

### R-M8 (Medium, confirmed) — CV scripts lack the `conflicting_sampleid` guard the regular scripts enforce

- `ml_svm.R:137-145` / `ml_svm_nofs.R:138-146` hard-error on a repeated sampleid with >1 class; `cv_ml_svm*.R` have no such check, and `make_cv_folds` silently uses each group's first label (`dat_transform.R:125`).

### R-M9 (Medium, confirmed) — `cv_ml_svm.R` visualizations use RAW features; `ml_svm.R` uses transformed

- `cv_ml_svm.R:200` subsets before the whole-dataset transform (:248-253); `ml_svm.R` transforms (:185) before subsetting (:245). All-samples PCA/hclust outputs differ in scale between twins for the same data (plot/model inconsistency, not leakage).

### R-M10 (Medium, confirmed) — `pred_classif.R` parses `NEWDATA_CENTER_SCALE` but never uses it

- Parsed at `:29`, never referenced; `rbioClass_svm_predict` calls (:74-77, :86-89) omit the argument. Review 3 (M-F5) verified the package default `center.scale.newdata=TRUE`, so new data is **always** re-centered with the model's stored training params: the user knob is silently inert. (Dedup: = M-F5.)

### R-M11 (Medium, suspicion) — prediction feature order follows the input CSV, not the model's order

- `pred_classif.R:59` `raw_sample_dfm[, names(raw_sample_dfm) %in% svm_rf_selected_features]` preserves CSV column order; a permuted-column CSV feeds features in the wrong order unless RBioClass matches by name. The 2D pred path accepts arbitrary user CSVs, so repo code should reindex by `svm_rf_selected_features` explicitly.

### R-M12 (Medium, confirmed) — univariate significance cutoffs: the documented `<=` pcutoff fix is not fully mirrored

- `univariate.R:314` uses `adj.P.Val <= UNI_ALPHA` but `:322` uses `<`; `:319` uses `P.Value <= pcutoff` but `:334` (multi-contrast, non-FDR) uses strict `<`. AGENTS.md records the strict-`<` boundary bug (RBioFS 0.8.3, "mirrored here in `R_files/univariate*.R`") — the multi-contrast branches still use `<`. Also `:314` `max()` of an empty selection warns and yields `-Inf` (unguarded, unlike the multi-contrast branch at :322-326).

### R-M13 (Medium, confirmed) — PLS-DA ROC output file: three different names across producer and messages

- Sink: `plsda_val_svm.R:237` `"_plsda_roc_roc_test.txt"` (doubled "roc"); user message `:338` `"_plsda_roc_auc_test.txt"`; shell messages `train_class.sh:327` / `connectivity_ml.sh:342` `"_plsda_results.txt"`. At least one is wrong; users are pointed at a file that may not exist.

### R-M14 (Medium, confirmed) — `pred_dat_process*.R` dereference `DAT_PROCESS_CONFIG` from the model RData but never use the values

- `pred_dat_process.R:29-31`, `pred_dat_process_2d.R:27-29`: dead reads; the object only exists because `merge_rdata` injects it post-hoc, so any model RData not produced through those shells (older models, manual merges, plsda models) makes prediction processing die at load-time dereference. The intended flag cross-check against `dat_transform_param` was never implemented (see M-F10).

### R-M15 (Medium, confirmed) — `plsda_val_svm.R` swallowed ncomp_select error leads to uncaught object-not-found two lines later

- `:136-148` wraps `rbioClass_plsda_ncomp_select` with `error = function(e) warning(e)` (continue), then `:150` unconditionally reads `plsda_m_plsda_ncomp_select$ncomp_selected`. Same pattern for `plsda_m_optim_perm` at `:328` after swallowed perm failures (:178-202). The `warning(e)` handlers create false resilience.

### R-M16 (Medium, confirmed divergence; extended by M-F2) — `center.scale` semantics diverge between regular and CV-only nested CV

- `cv_ml_svm.R:168` passes `center.scale = isTRUE(tr$minmax) || isTRUE(tr$zscore)` (user's `SVM_CV_CENTRE_SCALE` ignored) on RAW data; `ml_svm.R:213` passes `SVM_CV_CENTRE_SCALE` on data already repo-transformed (:176-178). Review 3 adds: `ml_svm.R` also omits `zscore=`/`minmax=` args, so package defaults (`zscore=TRUE, minmax=FALSE`) apply inside folds regardless of user config. Consequences: regular-mode double-normalization with minmax+centre_scale, and CV-only nested CV vs final model preprocessing mismatch when both transform flags are FALSE. See M-F2 for the full contract analysis.

### R-M17 — dedup: call-site duplicates of S-H1 (literal `"MODEL_FILE"`) and S-M1/S-M2 (check-before-assign). Counted once under the shell findings.

### R-L1..R-L12 (Low)

- **R-L1:** `input_dat_process_2d.R:59-61` cats `contrast_none_existent` without `quit()` (twin `input_dat_process.R:76-77` quits); only the shell's first-line check prevents downstream use.
- **R-L2:** dead `cat` after `next` (`ml_svm.R:486`, `ml_svm_nofs.R:324`, `cv_ml_svm.R:444`, `cv_ml_svm_nofs.R:270`).
- **R-L3:** misleading NCOMP_WARNING text: "Using default: number of classes - 1" but fallbacks use `ncomp = 1` (`plsda_val_svm.R:317`, `cv_plsda_val_svm.R:282`); wrong for 3+ classes.
- **R-L4:** scoreplot error handling diverges between plsda twins (`plsda_val_svm.R:219` reuses the ncomp message; retry `comps = 1:plsda_m_optim$ncomp` vs `comps = 1` in `cv_plsda_val_svm.R:210`).
- **R-L5:** unguarded trailing auto-print `plsda_m_optim_perm` (`plsda_val_svm.R:328`, `cv_plsda_val_svm.R:293`) errors on the last lines if the perm step failed earlier.
- **R-L6:** nofs scripts advertise PCA/hcluster outputs they never produce (`ml_svm_nofs.R:455-469`, `cv_ml_svm_nofs.R:368-378`; copy-paste from the FS twins).
- **R-L7:** `TRAINING_PERCENTAGE` upper bound unvalidated (`ml_svm.R:40`, `ml_svm_nofs.R:41`): a value > 1 passes and `dfm_rand[1:ceiling(n*80), ]` indexes past `nrow` → NA-padded training rows.
- **R-L8:** shell claims minmax+zscore ≡ zscore-only (`config_init.sh:350-352`, `pred_config_init.sh:58-60`), but `fit_dat_transform` applies min-max then centering sequentially (`dat_transform.R:21-32`), and the repo's "zscore" is mean-subtraction without scale division (`:13`). Contract/message mismatch.
- **R-L9:** univariate scripts break on repeated sampleids (`univariate.R:123`, `univariate_2d.R:114`: `colnames(E) <- raw_sample_dfm$sampleid` → duplicate column names); limma/RBioArray handling of duplicates is a suspicion.
- **R-L10:** `cv_ml_svm.R:150` warning cat'ed inside an active sink without trailing newline (goes to the results file, concatenates with the next line). Same wrong-channel family as S-M9.
- **R-L11:** `connectivity_ml.sh:243-254` lacks the `conflicting_sampleid` branch (= S-L7; counted once).
- **R-L12:** contrast parsing breaks on group names containing `-` (`input_dat_process.R:71-74`, `input_dat_process_2d.R:55-58`, `univariate*.R:212-215`/`:194-197`): contrasts are split on commas, re-joined with `-`, then split on `-`; a group named `HC-CTRL` fragments.

---

## 3. Methodology / leakage / statistical-rigor findings (review 3)

Review 3 read the **installed RBioFS source** (0.8.4.20261213) for `rbioClass_svm_ncv_fs_v3`, `rbioClass_svm`, `rbioClass_svm_cv_roc_auc`, `rbioClass_svm_roc_auc`, `rbioClass_svm_perm`, `rbioClass_plsda`, `rbioClass_plsda_roc_auc`, `rbioClass_plsda_perm`, `.assign_group_folds_stratified`, `rbioUtil_fscount_plot`.

### M-F1 (High, confirmed) — final-model `rbioClass_svm()` calls omit `sampleIds`: internal tuning CV and the reported internal accuracy are NOT group-aware

- `ml_svm.R:300-309`, `ml_svm_nofs.R:205-214`, `cv_ml_svm.R:264-272`, `cv_ml_svm_nofs.R:160-168`: none pass `sampleIds`, although `rbioClass_svm` forwards it to `tune.control(..., sampleIds=...)` (package source verified), and the repo already knows the fix (`dat_transform.R:187` passes `sampleIds` inside `group_aware_svm_cv()`).
- Consequences: (1) with default `tune.method="cross"`, the hyperparameter grid search uses row-level inner CV → subjects straddle inner train/validation → optimistic cost/gamma; (2) `svm_m$tot.accuracy` is row-level and printed as a headline result (`ml_svm.R:797`, `cv_ml_svm.R:656`, `ml_svm_nofs.R:441`, `cv_ml_svm_nofs.R:354`); (3) `rbioClass_svm_perm`'s observed statistic is exactly this inflated `tot.accuracy`, and permuted refits also lack `sampleIds` → the entire permutation apparatus ignores group structure on both sides.
- Trigger: any dataset with repeated sampleids. (`tune.method="boot"` can never be group-aware; only `"cross"` is fixable.)

### M-F2 (High, confirmed) — regular mode (`ml_svm.R`): nested CV runs on whole-train-transformed data with RBioFS-default in-fold transforms; the "-u screening runs on raw `_2D.csv`" contract is false here

- `ml_svm.R:176-177` transforms `training` with train-wide params, then `:206-226` feeds the **already-transformed** matrix to `rbioClass_svm_ncv_fs_v3` without `zscore=`/`minmax=` args (package defaults `zscore=TRUE, minmax=FALSE`, verified via `formals`). Three defects:
  - (a) Fold-level transform leakage in the "honest" estimate: the per-fold transform machinery only refits when `center.scale=TRUE`, and then on already-transformed data; with `SVM_CV_CENTRE_SCALE=FALSE` but minmax/zscore TRUE, the nested-CV accuracy and selected features come from data whose scaling included each fold's held-out rows (no test-set leakage; fold-level leakage in the reported estimate).
  - (b) User transform flags ignored inside folds: with `center.scale=TRUE` each fold z-scores regardless of `minmax_norm=TRUE`. The correct pattern is `cv_ml_svm.R:168-169`.
  - (c) Contract violation + crash combo: in-fold screening runs on transformed data, contradicting AGENTS.md; with `zscore_standardization=TRUE` + `-u` + `log2_trans=TRUE`, the package's `log2(x+2)` on z-scored values NaNs out (any value < -2) and hard-stops → repo tryCatch turns it into `fs_failure` → pipeline aborts on a documented-valid config.
- Contrast: `cv_ml_svm.R:156-169` (raw features + explicit flags) is correct.

### M-F3 (Medium, mechanism confirmed) — per-class AUC extraction is positional, but RBioFS `droplevels()` per fold → a fold missing an intermediate class silently mislabels every later class's AUC

- `ml_svm.R:388-394,459-474`, `cv_ml_svm.R:349-354,417-432`, `ml_svm_nofs.R:298-312`, `cv_ml_svm_nofs.R:244-258`: `out[j] <- svm_m_cv_svm_cv_roc_auc[[j]]$svm.roc_object[[i]]$auc` with `i` = position in the FULL data's class order. RBioFS builds each fold's `svm.roc_object` over `droplevels(cv_test_y)` levels only, and removes folds with NULL entries entirely. If fold j's test rows lack an intermediate class, position 2 is actually class C but is recorded as B; names come from whichever fold succeeds first (`final_cv_names`). No error, no warning; headline "Final CV <class> AUC(mean)" values are scrambled across classes.
- Secondary: `mean/sd` without `na.rm` at `cv_ml_svm.R:455-456`, `ml_svm_nofs.R:332-333`, `cv_ml_svm_nofs.R:278-279` (only `ml_svm.R:497-498` uses `na.rm=TRUE`).
- Trigger: any k-fold CV where a test fold misses a non-last class (routine with small k, unbalanced classes, or group folds concentrating a rare class).

### M-F4 (Medium, confirmed) — PLS-DA permutation `adjCV` switch implements the opposite of its stated intent

- `plsda_val_svm.R:173-177`, `cv_plsda_val_svm.R:172-176`: `if (length(unique(table(svm_training$y))) > 1)` counts *distinct class sizes*, not balance. Balanced binary (10/10) → 1 → `adjCV=FALSE`; unbalanced (10/12) → 2 → `TRUE`; any multiclass → always `TRUE`. The permutation null is built under an arbitrary metric choice.
- Trigger: always (the branch evaluates the wrong expression).

### M-F5 (Medium, confirmed) — prediction centering knob silently inert; `center.scale.newdata` hardcoded to the package default TRUE

- `pred_classif.R:29` parses `NEWDATA_CENTER_SCALE`, never references it; `rbioClass_svm_predict`'s `center.scale.newdata` defaults to TRUE (formals verified). New data is always re-centered/scaled with the model's stored training params — prediction-consistent, but the user-facing config (defaulted FALSE, echoed by the shell) does nothing and warns nothing. (Dedup: = R-M10.)

### M-F6 (Medium, confirmed) — PLS-DA validation segments are not group-aware

- `plsda_val_svm.R:115-134,150-170`, `cv_plsda_val_svm.R:119-138,150-156`: `pls::mvrCv` cuts random row segments; `rbioClass_plsda` has **no** group/sampleId parameter (formals verified). With repeated sampleids, each validation segment's training side contains near-duplicate rows of subjects in its validation side → optimistic segment RMSEP → `rbioClass_plsda_ncomp_select` picks ncomp on a biased curve and `rbioClass_plsda_perm` p-values inherit the bias. AGENTS.md does not explicitly claim group-awareness for PLS-DA (contract-silence hole), but this violates the repo's own group-awareness principle.
- Trigger: repeated sampleids + any `PLSDA_VALIDATION != "none"`.

### M-F7 (confirmed; upgrades R-H6 from suspicion) — `rbioUtil_fscount_plot(NULL)` hard-stops on NULL (class check verified in package source) → single-feature regular-mode runs die before `save()`

- `ml_svm.R:749-753` runs the plot before `save()` (:758-765) and `write.csv` (:756) with `svm_nested_cv_fs = NULL` (:198) in single-feature mode. All heavy computation is lost; `check_file` then kills the pipeline. Trigger: one feature column, regular mode, FS enabled.

### M-F8 (Low, confirmed) — `save()` fragility after a caught ROC error

- `ml_svm.R:435-527` handler only `cat`s; `svm_m_training_svm_roc_auc` / `svm_m_test_svm_roc_auc` are not pre-initialized (unlike `rffs_nested_cv_auc`/`final_cv_auc` at :199-202,434), so a pre-assignment ROC error → handler swallows → `save()` at :758-765 fails on missing names → model artifact lost. Partial same pattern in `cv_ml_svm.R:627-634`. (Dedup: = R-M4.)

### M-F9 (Low, confirmed) — `load_dat_process_config()` silent no-transform fallback

- `dat_transform.R:227-238`: missing config RData → FALSE/FALSE, no warning; ML scripts then train untransformed while the user's config says otherwise; prediction stays self-consistently untransformed, so the failure is invisible end-to-end. (Dedup: = R-M1.)

### M-F10 (Low, confirmed) — prediction scripts skip the transform silently when `dat_transform_param` is absent

- `pred_dat_process_2d.R:60`, `pred_dat_process.R:80`: `if (exists(...) && !is.null(...))` with no else-warning. Legacy/hand-edited model files → untransformed prediction against a transformed-trained model, silently wrong probabilities. (Related dead reads: R-M14.)

### M-F11 (Low, informational) — the reported "Final CV" estimate is selection-biased by construction; outputs don't mark the distinction

- `ml_svm.R:320-330`, `cv_ml_svm.R:280-290`: `group_aware_svm_cv()` itself is leak-free (verified), but the feature set it evaluates was selected using all the rows it cross-validates over. The results file presents "nested" and "final CV" numbers under parallel headings without noting that the latter is selection-inflated. Design property, not an implementation defect.

---

## 4. Baseline confirmations (things checked and found correct)

- No 0/1 flag-polarity inversions in any classification path; `-k` is a true deprecated alias of `-u` with WARNING (`sys_init_class_2d.sh:120-132`).
- ML step consumes raw `_2D.csv`, never `_w_prior.csv` (`train_class.sh:126`, `connectivity_ml.sh:155`).
- Input-processing scripts write raw data + flags-only config RData (`input_dat_process*.R`).
- In-fold univariate screening is per-fold on fold-training rows (`rbioClass_svm_ncv_fs_v3` `nested_cvfs_func`, `P.Value <= pcutoff`), package source verified.
- Nested-CV outer folds group-aware when `sampleIds` passed (`ml_svm.R:209`, `cv_ml_svm.R:164`; package `.assign_group_folds_stratified`).
- CV-only per-fold transform: raw features + explicit `zscore`/`minmax` flags (`cv_ml_svm.R:156-169`).
- Regular-mode transform fit on training rows only, applied to test (`ml_svm.R:174-179`).
- `group_aware_svm_cv()` core mechanics (`dat_transform.R:165-201`): per-fold transform fit, group-aware inner tuning via `sampleIds` (:187), empty-fold guard (:168-175), `make_cv_folds` keeps repeated sampleids in one fold (:123-133).
- Final train/test split group-aware + class-stratified + conflict guard (`ml_svm*.R:137-168`).
- `dat_transform_param` persisted in all four model RData files; prediction applies it by name-match with no re-fit (`pred_dat_process*.R`).
- PLS-DA validation CV is per-segment center+scale; segment metrics are invariant to affine pre-transforms, so the twins' transform divergence cannot leak segment statistics.
- ncomp selection independent of held-out data; PLS-DA test-set AUC centering uses training-fitted params.
- Single-call ROC/AUC paths (`rbioClass_svm_roc_auc`, `rbioClass_plsda_roc_auc`) are name-based and cannot mislabel classes (unlike the multi-fold positional extraction, M-F3).
- All `args[N]` ↔ shell argument orderings for the classification R scripts match their call sites.
- `DAT_PROCESS_CONFIG$MINMAX_NORM/ZSCORE_STAND` field names consistent between producer and reader.

## 5. Bottom line

The repo's leakage-proof claims are **genuinely implemented** for: CV-only nested CV (raw data, per-fold transform, per-fold univariate, group-aware folds), the transform split/persist/apply contract, and the PLS-DA transform story. They are **not fully implemented** for: (1) the final-model path — every `rbioClass_svm()` call omits `sampleIds`, so tuning, the headline internal-CV accuracy, and the permutation test ignore group structure (M-F1); (2) regular-mode nested CV — runs on whole-train-transformed data with package-default in-fold transforms, contradicting the "screening on raw `_2D.csv`" contract (M-F2). The prediction path is currently non-functional end-to-end (S-C2 → S-C1/S-H1 → R-C1). The most dangerous silent-correctness bugs in training outputs are M-F3 (positional AUC mislabeling) and M-F4 (inverted `adjCV`).

## 6. Dedup map

| Unique ID(s) | Duplicates |
|---|---|
| S-C2 | shell review L8 (upgraded by maintainer verification) |
| S-H1 | R review M17 (first half) |
| S-M1 / S-M2 | R review M17 (second half) |
| S-L7 | R review L11 |
| R-H6 | M-F7 (merged; M-F7's package-source read upgraded it from suspicion to confirmed) |
| R-M1 | M-F9 |
| R-M4 | M-F8 |
| R-M10 | M-F5 |
| R-M16 | extended (not duplicated) by M-F2(b) |

## 7. Suggested fix priority (for a later session — nothing fixed here)

1. **S-C2**: remove the trailing space after the backslash at `pred_config_init.sh:18` (restores any prediction run at all).
2. **S-C1 / R-C1**: create `PREDICTION/` + `PREDICTION_LOG/` in the prediction path; save `svm_rf_selected_features` in both nofs writers (or fall back in `pred_classif.R`); make `predict_class.sh` treat empty stdout as failure.
3. **S-H1**: add the missing `$` at `connectivity_predict.sh:35`.
4. **R-H1**: resolve `RES_OUT_DIR` to absolute before `setwd` and use bare filenames for outputs.
5. **M-F1 / M-F2**: pass `sampleIds` to every final-model `rbioClass_svm()` call; make regular-mode nested CV receive raw data with explicit `zscore`/`minmax` flags (mirror `cv_ml_svm.R:156-169`).
6. **S-M9 / R-H4 / M-F3 / M-F4**: move sentinels outside the sink (or exit nonzero); `<<-` in nofs handlers; name-based per-class AUC extraction; fix the `adjCV` balance expression.
7. **S-M2 / S-H2**: swap the two pred help files back; add `AFLAG` mandatory check; fix check-before-assign ordering in both pred scripts.
8. Remaining Medium/Low items can be batched per file.

## 8. Verification gaps

- RBioFS/RBioClass package behavior was verified by reading the **installed** source (review 3) but nothing was executed end-to-end; runtime confirmation of M-F3's mislabeling and R-H5's prediction failure is still pending.
- Items marked suspicion: R-M2 harm magnitude, R-M11 (feature-order dependence on package internals), R-L9 (limma duplicate column handling).
- R-M7 downgraded to latent after level-set tracing (no live trigger constructed).
- No regression tests exist; fixes should land with the `data/leakage_canary/` suite extended to cover the new group-awareness and sentinel-channel cases.

---

## 9. Addendum — dedicated `methodologist` rerun (2026-12-15, after subagent-model fix)

The original methodology pass ran via the `general` agent (the `methodologist`/`skeptic` persona models were unavailable at the time). After the models were fixed, the dedicated `methodologist` reran the brief with two jobs: independently verify/refute M-F1..M-F11, and hunt for new findings. Its session could not read the R library, so package-internal facts were carried over from the first pass; all repo-side facts were re-verified directly. Maintainer adjudication of the contested claims follows each item.

### 9.1 Verdicts on M-F1..M-F11 (second-pass)

| ID | Verdict | Notes |
|---|---|---|
| M-F1 | CONFIRMED | Independently re-verified, incl. the `rbioClass_svm_perm` observed-statistic chain (`ml_svm.R:340-346`). |
| M-F2 | CONFIRMED (core) | The log2-on-z-scored-data NaN-crash sub-claim is downgraded to **suspicion** (package formula not re-readable in that session). Double-transform estimator mismatch (nested CV vs final model) additionally confirmed. |
| M-F3 | PARTIALLY CONFIRMED | Repo-side positional extraction confirmed in all four scripts; the package-side per-fold `droplevels()` trigger rests on the first pass's source read. |
| M-F4 | PARTIALLY CONFIRMED — **severity downgraded Medium → Low** | `length(unique(table(y))) > 1` is FALSE only when all classes are exactly equal-sized, so it is a crude but directionally sane proxy (balanced → no adjCV; anything else → the conservative branch). Misfires only on near-balanced sets like {50,51}. |
| M-F5 | CONFIRMED | Dead knob re-verified (`pred_classif.R:29` vs :74-89); shell plumbs it (`predict_class.sh:74`, `connectivity_predict.sh:77`). |
| M-F6 | CONFIRMED | Group info is structurally unavailable: `svm_m$inputX` carries no sampleid column. |
| M-F7 | CONFIRMED | Repo side re-verified; package hard-stop carried over. |
| M-F8 | CONFIRMED | Plus extension: `rffs_nested_cv_auc` init also missing if the first tryCatch (`ml_svm.R:372-383`) fails. |
| M-F9 | CONFIRMED | |
| M-F10 | CONFIRMED (currently latent) | In current code both pred scripts die earlier at the `DAT_PROCESS_CONFIG` dereference for non-shell models (see 9.2 B-N1 adjudication), so this guard is unreachable dead protection today. |
| M-F11 | CONFIRMED (informational) | |

### 9.2 New findings from the rerun (Part B), adjudicated

- **B-N3 (High, CONFIRMED by maintainer) — `ml_svm_nofs.R:238` references bare `SVM_PERM_METHOD` (undefined variable).**
  `if (input_n_total_features == 1 && SVM_PERM_METHOD == "by_feature_per_y")` — the variable only exists as `CONFIG_LIST$SVM_PERM_METHOD` (`:61`); the three twin scripts correctly use `CONFIG_LIST$` (`ml_svm.R:335`, `cv_ml_svm.R:295`, `cv_ml_svm_nofs.R:190`). `&&` short-circuits, so the crash fires only in `-l` mode with exactly one feature column: "object 'SVM_PERM_METHOD' not found" before the permutation test and `save()` → model lost. Verified by direct read.
- **B-N5 (Medium, confirmed repo-side) — permutation-test exchangeability violated with repeated sampleids.**
  `rbioClass_svm_perm(object = svm_m, ...)` (`ml_svm.R:340-346`, `ml_svm_nofs.R:243-249`, cv twins) operates on a model trained without `sampleIds` (M-F1). Row-level label permutation treats within-subject rows as exchangeable, so the reported p-value is invalid inference-wise — a distinct consequence from M-F1 (which covers tuning and the point estimate). Package-side permutation unit carried over from first pass.
- **B-N6 (Medium, suspicion) — fold-level class-level inconsistency in `group_aware_svm_cv` and downstream AUC loops.**
  `dat_transform.R:159` takes `levels(y)` from the full dataset and `:184` passes `factor(tr_i$y, levels = levels(y))` to every fold; a fold whose training rows miss a class gets empty levels (package behavior unknown). Combined with AUC loops sized by full-data class count, this is an in-repo trigger for the M-F3 failure mode, independent of package `droplevels`.
- **B-N7 (Low, confirmed) — incompatible estimators printed side by side.**
  `group_aware_svm_cv` fits folds with `svm.cross.k = 0` (`dat_transform.R:185`) while the final model uses `svm.cross.k = SVM_CROSS_K` (`ml_svm.R:303`); the results file prints the latter's "Total internal cross-validation accuracy" (`ml_svm.R:797`) next to the former's per-fold numbers. Different internal-CV schemes, different questions; the headline one is not group-aware (M-F1).
- **B-N11 (Low, CONFIRMED by maintainer) — `random_state = 0` silently disables seeding.**
  `if (CONFIG_LIST$RANDOM_STATE) set.seed(...)` (`ml_svm.R:118-120` and all twins): 0 is falsy in R, so a user setting `random_state=0` gets an unseeded run — folds, tuning, and permutations non-reproducible with no warning. Verified by direct read.

### 9.3 Rerun items rejected as duplicates or refuted

- **B-N1 (claimed Critical: "`DAT_PROCESS_CONFIG` never in the model RData → prediction always crashes") — REFUTED by maintainer.** `merge_rdata "$dat_config_file" "$svm_model_file"` runs unconditionally after `check_file` in both training scripts (`train_class.sh:257`, `connectivity_ml.sh:272`) and covers all four model variants (regular/CV-only × FS/nofs, `train_class.sh:241-252`). The merge injects `DAT_PROCESS_CONFIG` into every shell-produced model RData, so `pred_dat_process*.R:29-31` works for them. The residual fragility for models **not** produced through those shells (older models, manual merges, plsda models) is already captured as R-M14 / M-F10 and stays at its original severity.
- **B-N2** = duplicate of S-H1 (literal `"MODEL_FILE"` at `connectivity_predict.sh:35`).
- **B-N4** = duplicate of R-L1 (`input_dat_process_2d.R:59-61` sentinel without `quit()`); the rerun adds a useful downstream note: because the sentinel string differs from what the shell checks, the pipeline continues into `makeContrasts` (`univariate_2d.R:197`) and errors mid-analysis far from the cause. R-L1 may merit a Low→Medium upgrade when triaged.
- **B-N8** = duplicate of R-M15 (swallowed `ncomp_select` error → uncaught use at `plsda_val_svm.R:150`); rerun adds that `cv_plsda_val_svm.R:140-147` doesn't even wrap the call.
- **B-N9 (suspicion: PLS-DA test ROC `center.newdata=TRUE` implies test-dependent preprocessing) — REFUTED by the first pass's package source read:** `rbioClass_plsda_roc_auc` applies `.apply_zscore_minmax(newdata, params = object$centerX)`, i.e., training-fitted params, never the new batch's statistics. No finding.
- **B-N10** = duplicate of R-M11 (prediction feature order follows the input CSV).

### 9.4 Updated counts after rerun + adjudication

| Severity | Before (§Executive summary) | After | Delta |
|---|---|---|---|
| Critical | 3 | 3 | B-N1 refuted |
| High | 11 | 12 | +B-N3 |
| Medium | 28 | 30 | +B-N5, +B-N6 (suspicion); M-F4 removed (downgraded) |
| Low | 22 | 24 | +B-N7, +B-N11; +M-F4 |
| **Total unique** | ~64 | **~69** | +5 new, 0 net from refutations |

Rerun's "claims verified as correctly implemented" list (10 items) is consistent with §4 and adds no contradictions; no changes needed there.

### 9.5 Fix-priority additions

- B-N3 joins priority item 5's file batch (`ml_svm_nofs.R` one-line fix: `CONFIG_LIST$SVM_PERM_METHOD`).
- M-F4's downgrade means the `adjCV` expression fix (`plsda_val_svm.R:173-177`, `cv_plsda_val_svm.R:172-176`) drops from priority 6 to a Low-batch item; a correct balance test (e.g., max/min class ratio) would still be an improvement.
- B-N5 is fixed for free once M-F1 is fixed (passing `sampleIds` into the final-model fit also makes the permutation unit group-aware, if the package forwards it into `rbioClass_svm_perm`'s refits — verify at fix time).

## Addendum (2026-12-17, Phase 2 plan/execution sessions — appended per the plan's bookkeeping rule; §9 is NOT re-edited in place)

- **N-P2-1 (Medium, new finding recorded during the 2026-12-17 plan re-verification; full text in `docs/sessions/session-20261217-phase2_silent_correctness_fix_plan.md` §1.3):** `train_class.sh` guards the whole sentinel `case` with `if [ $LFLAG -eq 1 ]`, so the `conflicting_sampleid` check never runs in nofs mode even though `ml_svm_nofs.R` emits that sentinel; `connectivity_ml.sh` checks `fs_failure` with no `LFLAG` guard and has no `conflicting_sampleid` branch at all (overlaps S-L7). Fixed in Phase 2 batch 2c (commit `c67aa89`): line-grep checks per decision D1 — `conflicting_sampleid` in all modes, `fs_failure` only when the FS scripts run.
- **B-N5 refutation of §9.5's "fixed for free" claim:** verified against the installed RBioFS 0.8.4.20261213 — `rbioClass_svm_perm` has NO `sampleIds` formal, and its three permuted-refit calls to `rbioClass_svm(...)` do not pass `sampleIds`. §9.5's conditional ("if the package forwards it") is therefore false for the installed version: fixing M-F1 does NOT make the permutation null group-aware. Handled per the roadmap's dependency rule (record, do not hack around): Phase 2 batch 2a prints a results-file warning when repeated sampleids exist (decision D4), and a package follow-up is recorded in the Phase 2 plan §8. B-N5's severity stands; its fix is package-side.
- **Execution-time finding (2026-12-17, batch 2a extension D8):** e1071mc's `svm_mc.default` ignores `sampleIds` entirely when `n_cores <= 1`, so passing `sampleIds` alone cannot make the reported internal-CV accuracy group-aware on the default single-core path. The user-approved D8 extension forces `n_cores >= 2` when repeated sampleids exist. This also exposed an e1071mc defect (group-aware internal CV crashes on empty test folds; recorded as a package follow-up in the Phase 2 plan §8/§10). Neither item changes any severity in §9; both are recorded here so future readers of this assessment see the settled Phase 2 state.

## Addendum (2026-12-18/19, Phase 3 plan + execution sessions — appended per the plan's bookkeeping rule; §-bodies are NOT re-edited in place)

- **R-M11 suspicion resolved: CONFIRMED (fix required).** Verified 2026-12-18 against the installed RBioFS by deparse: `rbioClass_svm_predict` validates only `ncol(newdata) != ncol(object$inputX)`, converts a data.frame via `as.matrix()` (dropping names), and feeds the matrix positionally; there is no name matching anywhere in the path. The pre-fix `pred_classif.R` membership subset preserved CSV column order, so a permuted-column input CSV fed features in the wrong order and yielded wrong probabilities with no error. Fixed in Phase 3 batch 3c (commit `612e59e`) by reindexing with `raw_sample_dfm[, svm_rf_selected_features, drop = FALSE]`; canary PC1 demonstrates red→green (permuted-column input now yields a byte-identical `data_subset.csv`). A package-side name-matching feature in `rbioClass_svm_predict` remains a nice-to-have (recorded in the Phase 3 plan §8), not a requirement.
- **N-P3-1 (Medium, new finding recorded during the 2026-12-18 plan re-verification; full text in `docs/sessions/session-20261218-phase3_prediction_path_correctness_fix_plan.md` §1.3):** `pred_classif.R`'s feature subset had no `drop = FALSE`, so single-feature FS-mode models could not be used for prediction (single-column slice drops to a vector; `rownames<-` then `x[i, ]` fail). Execution found the defect is two drops deep: the in-loop `x[i, ]` slices drop a single-column data.frame to a vector too, and the package rejects non-matrix/data.frame newdata. Fixed in commits `612e59e` + `761cace` (Phase 3 plan deviation DV3); canary PC1b demonstrates red→green. Side effect worth knowing: `data_subset.csv` column order now follows the model's feature list rather than the input CSV order (values per column unchanged).
- **Roadmap filing correction for R-L1:** the roadmap lists R-L1 (contrast sentinel without `quit()`) under batch 3d's pred-script file set; the actual file is the training-side `input_dat_process_2d.R` (the conn twin `input_dat_process.R` already has the `quit()`). Kept in batch 3d (exit-status/sentinel discipline) with the file list corrected in the Phase 3 plan §1.1; fixed in commit `93c41e9`. Execution also showed the pre-fix consequence is worse than the assessment implied: a bad contrast did not merely die downstream, the full training completed as a false success (canary PC6 red baseline, exit 0).
