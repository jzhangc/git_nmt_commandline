# `-k` deprecation: equivalence assessment of `-k`/`-u` and data-flow reference

Date: 2026-11-30
Scope: all four training entry scripts (`train_class.sh`, `train_reg.sh`,
`connectivity_ml.sh`, `connectivity_ml_reg.sh`) and their shared
`scripts/sys_init_*.sh` / `scripts/config_init*.sh` flag plumbing.
Task: after the leakage-proofing work (2026-10-16 transform separation,
2026-11-26/28 classification audit, 2026-11-30 conn audit), assess whether `-k`
and `-u` are functionally identical. If so, deprecate `-k` (compatibility alias
of `-u`), update help text, and add a runtime WARNING.

## Verdict of the assessment

- **Classification (2D + conn): identical (at the model level).** Both `-k` and
  `-u` fed the raw `_2D.csv` with `CVUNI=TRUE`: the univariate screening ran
  inside each nested CV fold (RBioFS `univariate.fs`), the transform fit scope
  and CV structure were the same. Residual differences were artifact-level
  only (`-k` additionally forced `uni_analysis=TRUE`, changing `_w_prior.csv`
  content and univariate plots/tables; different console wording).
- **Regression (2D + conn): NOT identical (pre-change).** `train_reg.sh:101-106`
  / `connectivity_ml_reg.sh:121-126` still fed the **whole-dataset
  `_w_prior.csv` pre-filter** to the ML step under `-k` (feature selection used
  test-set labels — the exact leak removed from classification on 2026-11-26),
  and never set `CVUNI=TRUE`, so `-k` ran `univariate.fs = FALSE` while `-u`
  ran `univariate.fs = TRUE`. The 2026-11-28 audit had documented this as
  out-of-scope (residual R2).
- **Decision (user-approved):** port the 4-line classification fix to both
  regression scripts (raw `_2D.csv` + `CVUNI` from flag parsing), making
  `-k` identical to `-u` in all four pipelines, then deprecate `-k` everywhere.

## Data flow and how the transformations are applied (post-change)

```
raw input (.csv / .mat)
  └─ input_dat_process*.R / reg_input_dat_process*.R        [RAW: no transform]
       ├─ OUTPUT/<base>_2D.csv                               (raw features)
       └─ OUTPUT/<base>_data_processing_config.RData         (MINMAX_NORM / ZSCORE_STAND flags)
            │
univariate*.R (config uni_analysis; optional)
       └─ <base>_w_prior.csv + sig plots/tables              (whole-dataset screen;
            NOT fed to the ML step since the 2026-11-26 audit)
            │
raw _2D.csv ────────────────────────────────────────────────┐
                                                            ▼
ML / CV stage (ml_svm* / reg_ml_svm* / cv_ml_svm* [+ _nofs twins])
  • -u on (CVUNI=TRUE): univariate screening INSIDE each nested CV fold
    (RBioFS univariate.fs) on the raw data
  • Regular mode (-x off):
      group-aware train/test split (repeated sampleids stay on one side)
      → transform_train_test(): fit per-feature min-max/z-score on TRAIN rows
        only, apply the same params to train + test (LEAK-FREE)
      → final-CV estimate svm_m_cv via group_aware_svm_cv() on the RAW data
        (per-fold transform fit, group-aware outer folds)
      → final model fit on the transformed train set
      → *_final_svm/svr_model.Rdata persists dat_transform_param (TRAIN-only fit)
  • CV-only mode (-x on):
      nested CV (rbioClass_svm_ncv_fs_v3) gets RAW data + sampleIds; the
      package fits the transform per outer fold on the fold's training rows
      → final model trained on ALL data (all data = its training set):
        whole-dataset transform applied right before fitting (not a leak for
        the artifact); dat_transform_param = whole-set fit
  • -l on: no feature selection (nofs path, same transform semantics)
                                                            │
prediction (predict_class.sh / connectivity_predict.sh)     ▼
  pred_dat_process*.R: load(MODEL.Rdata) → apply_dat_transform(new data,
  persisted params). APPLY only — NEVER re-fit. Columns matched by name.
```

Key invariants: transform params are fit on training rows only (per fold for
CV estimates, on the final model's own training set for the artifact); the
test/prediction sets only ever receive previously fitted params; univariate
feature selection (when used) happens inside CV folds, never on the whole
dataset.

## Changes (this session)

| File | Change |
|---|---|
| `scripts/sys_init_class_2d.sh`, `sys_init_reg_2d.sh`, `sys_init_class_conn.sh`, `sys_init_reg_conn.sh` | `k)` case: no longer sets `KFLAG=0`; prints the deprecation WARNING (stderr) and sets `UFLAG=0` + `CVUNI=TRUE` (alias of `u)`). `KFLAG` default line removed. `opt_flag_check`: `--mutex "KFLAG:UFLAG"` and the `KFLAG` display triple removed (`-k` and `-u` can now be passed together; both = `-u`). |
| `train_class.sh`, `connectivity_ml.sh` | KFLAG conditional removed; `dat_ml_file` is always the raw `_2D.csv`; console display now branches on `CVUNI` instead of `KFLAG`. |
| `train_reg.sh`, `connectivity_ml_reg.sh` | **Leak fix:** `-k` no longer selects the whole-dataset `_w_prior.csv`; `dat_ml_file` is always the raw `_2D.csv` with `CVUNI` from flag parsing (in-fold screening). Console display updated to `ON (in-fold, leakage-proof)` / raw file, matching classification. |
| `scripts/config_init.sh`, `scripts/config_init_reg.sh` | Removed the `-k` → `uni_analysis=TRUE` auto-forcing (dead after aliasing; `-u` never forced it either, so `-k` ≡ `-u` now). Whole-dataset univariate plots/tables remain available by setting `uni_analysis=TRUE` in the config. |
| `src/help_var_class_2d`, `help_var_class_conn`, `help_var_reg_2d`, `help_var_reg_conn` | `-k` line: marked DEPRECATED (compatibility only) with the reason (original pre-filter leaked test-set labels into feature selection); points to `-u`. `-u` line: now the primary-option wording (in-fold screening, leak-free, group-aware). "Mutually exclusive" notes removed. |
| `R_files/reg_input_dat_process_2d.R` | Follow-up fix (exposed by the regression `-k` fix): non-numeric columns (e.g. `groupid` carried in tabular csvs) are dropped from the feature set before `_2D.csv` is written, so `fit_dat_transform` no longer crashes on character columns. Mirrors the classification processor's explicit exclusion of the group column. |
| `R_files/reg_ml_svm.R` | Follow-up fix (exposed during verification): the nested-CV failure handler passed the condition object `e` to `cat()` directly, so the handler itself crashed (`argument 3 (type 'list') cannot be handled by 'cat'`) and hid the real error. Now `paste0(...)` like every other handler in the repo (incl. the classification twin `ml_svm.R:229`). |
| `train_reg.sh` | Follow-up fix (exposed during verification): the final config merge used the undefined variable `dat_config_file` (the classification scripts' name) instead of `dat_process_config_file` (set at line 64), so every completed regression run exited 1 at the merge step and the model RData lacked `dat_transform_param` (which prediction needs). One-variable fix at line 226. |
| `README.md` | New changelog entry `0.5.x-20261130`. |
| `AGENTS.md` | Flag conventions updated: `-u` primary, `-k` deprecated alias, `KFLAG` removed; pitfall bullet updated (`UFLAG=1` = off). |
| `docs/project_workflow.dot` (+ regenerated `.svg`) | Stale `univ -> ml` edge (`_w_prior.csv` fed to ML) removed; univariate node now marked optional/plots-only; `raw -> ml` edge annotated with the in-fold screening behavior. |

WARNING text (printed to stderr once per run, inside the `k)` getopts case):

```
WARNING: -k is deprecated and will be removed in a future release. It is now an
alias of -u: the original -k pre-filter (univariate screen on the whole
dataset) leaked test-set labels into feature selection, and after the
2026-11-26 leakage audit -k behaves exactly like -u. Please use -u instead.
```

Behavioral notes:

- `-k -u` together no longer errors (the mutual-exclusion check is gone); it
  is equivalent to `-u`.
- `-k` no longer forces `uni_analysis=TRUE`. Users who relied on `-k` for the
  whole-dataset univariate plots/tables set `uni_analysis=TRUE` in the config.
- `_w_prior.csv` is still written by `univariate*.R` (artifact), but no
  pipeline feeds it to the ML step.
- Prediction scripts are unaffected (no `-k`/`-u`).

## Verification

Runtime smoke suite (scratch dir
`/private/var/folders/h0/y9lck4c90jzgw8k3xs0h6zlc0000gn/T/opencode/ukverify/`):

| Run | Pipeline | Flags | WARNING | ML input | ON/OFF line | exit | Result |
|---|---|---|---|---|---|---|---|
| R1 | train_class.sh 2D | `-k -x` | printed (stderr) | `canary_group_2D.csv` | ON (in-fold, leakage-proof) | 0 | PASS |
| R2 | train_class.sh 2D | `-k -u -x` | printed | `canary_group_2D.csv` | ON (in-fold, leakage-proof) | 0 | PASS (no mutual-exclusion error) |
| R3/R3b | train_reg.sh 2D | `-k` | printed (1×) | `freq_4_beta_power_2D.csv` | ON (in-fold, leakage-proof) | 1 → 1* | alias PASS*; failure data-dependent (near-collinear `y = Amygdala_L`) |
| R4/R4b | train_reg.sh 2D | `-u` | none (correct) | same | same | 1 → 1* | alias PASS*; identical to R3 (equivalence confirmed) |
| R5 | connectivity_ml.sh conn | `-k -x` | printed | `canary_conn_group_2D.csv` | ON (in-fold, leakage-proof) | 1 | see residual D1 (pre-existing, `-u` path) |
| R6 | help text | `-h` | n/a | n/a | n/a | 0 | PASS (DEPRECATED + new -u lines) |
| R7c | train_reg.sh 2D, full pipeline | `-k` | printed (1×) | `working_el_rev2_effort_encoded_2D.csv` | ON (in-fold, leakage-proof) | **0** | **PASS** (model saved, `dat_transform_param` present, merge OK) |

Regression rounds (all with `train_reg.sh`; R3/R4 on
`freq_4_beta_power.csv`, R7/R7b/R7c on `working_el_rev2_effort.csv`):

- **Round 1 (R3 `-k`, R4 `-u`):** crashed in `fit_dat_transform`
  (`dat_transform.R:28`, `colMeans` on a character column). Root cause:
  `reg_input_dat_process_2d.R:54` dropped only `sampleid`/`y`, so extra columns
  carried in the csv (e.g. `groupid` — regression has no `-g` flag, so such
  columns were always treated as features) survived into `_2D.csv`. The old
  `-k` path masked this by feeding the features-only `_w_prior.csv`; the old
  `-u` path failed identically, so the bug is pre-existing. **Fix (this
  session):** `reg_input_dat_process_2d.R` now drops non-numeric columns from
  the feature set (mirroring how the classification processor excludes the
  group column, `input_dat_process_2d.R:65`).
- **Round 2 (R3b/R4b):** transform passed; nested CV then surfaced
  (a) the `reg_ml_svm.R:191` handler bug (condition object into `cat()`) —
  **fixed** with `paste0`; (b) a data-dependent nested-CV failure
  (`task 1 failed - "Model is empty!"`, e1071) with `y = Amygdala_L`, i.e. a
  regional power column nearly collinear with the other 89 regional features.
  Identical for `-k` and `-u` (alias equivalence holds).
- **Round 3 (R7 `-k`, `y = effort`):** `effort` is categorical (character:
  none/low/medium/high) — regression requires a numeric response
  (RBioFS `splines::ns()` on `y`); the (now working) handler reports the
  underlying error. Data/user constraint, not a code bug.
- **Round 3 control (R7b, `effort` ordinally encoded in a scratch csv):**
  full ML pipeline green (nested CV 10/10, best RMSE 0.940 ± 0.131, 9 features,
  SVR model saved, permutation p = 0.34), but exit 1 at the final config merge:
  **latent pre-existing bug** — `train_reg.sh:226` referenced the undefined
  `dat_config_file` instead of `dat_process_config_file`, so every completed
  regression run failed the merge and the model RData lacked
  `dat_transform_param` (prediction would have been broken). **Fixed**
  (one variable name).
- **Round 4 (R7c, same command as R7b):** see table above (final result).

## Residuals (pre-existing, out of scope here)

- **D1 (found by R5):** conn CV-only with in-fold univariate
  (`cv_ml_svm.R` + `rbioClass_svm_ncv_fs_v3`, `univariate.fs=TRUE`) hard-
  terminates R mid nested CV (after outer fold ~6/10) with no error message —
  not catchable by the `tryCatch` in `cv_ml_svm.R`, no crash report found.
  Pre-existing: this path is only reachable via `-u` (old `-k` for conn ran
  `CVUNI=FALSE`), so the deprecation did not change who hits it. A baseline
  `CVUNI=FALSE` run did not crash but timed out at ~15 min (slow, separate
  issue). Needs a dedicated RBioFS/package-level investigation.
- **Recommendation (not done, out of scope):** add an early numeric-y
  validation to `reg_input_dat_process_2d.R` + `reg_input_dat_process.R`
  (new token in the existing `none_existent`/`na_values`/`single_value`
  pattern plus an `elif` branch in both regression entry scripts) so a
  categorical response fails in seconds with a clear message instead of
  burning the full nested CV.

- **Regression nested CV / final-CV estimate:** `reg_ml_svm.R` /
  `cv_reg_ml_svm.R` still use the base `rbioClass_svm_ncv_fs` (row-level outer
  folds, no `sampleIds`) and compute `svm_m_cv` on pre-transformed data — the
  same pre-audit pattern documented as R2 in
  `docs/sessions/session-20261128-leakage_group_awareness.md`. The `-k` feature-selection
  leak is fixed, but group-awareness of the regression CV itself is not.
  `group_aware_svm_cv()` is ready to apply the same way.
- **CV-only PLS-DA validation** (`cv_plsda_val_svm.R`): package-side mean-only
  leak (residual R1, unchanged).
- **Canary coverage:** `data/leakage_canary/` covers the two classification
  pipelines only; no regression canary exists.
- `data/test_util.sh` (scratch) and the generated `data/docs/*.html` still
  carry pre-change `-k`/`_w_prior.csv` wording.

> **Residual status update (2026-12-10):** both residuals above are resolved.
> The regression canary residual was resolved for the 2D pipeline on
> 2026-12-06 (RG1-RG3, see
> `docs/sessions/session-20261206-reg_nested_cv_group_awareness_implementation.md`) and
> for the connectivity regression pipeline on 2026-12-10 (RG1R-RG3R in
> `data/leakage_canary/run_canaries_conn_reg.sh`). The stale-wording residual
> was resolved per
> `docs/sessions/session-20261210-k_deprecation_residuals_assessment.md` (implemented
> in `docs/sessions/session-20261210-k_deprecation_residuals_implementation.md`). The
> conn-regression canary work also uncovered and fixed a live flag-plumbing
> bug: `-l` and `-x` were missing from the getopts string in
> `scripts/sys_init_reg_conn.sh`, so every `connectivity_ml_reg.sh -l` / `-x`
> invocation failed with "Invalid option". (History above is kept as written.)

## Reproduction

```bash
cd /Users/jingzhang/Documents/git_repo/git_nmt_commandline
T=/private/var/folders/h0/y9lck4c90jzgw8k3xs0h6zlc0000gn/T/opencode/ukverify
# -k must print the deprecation WARNING and use the raw _2D.csv
mkdir -p $T/r1
bash train_class.sh -i data/leakage_canary/canary_data/canary_group.csv \
  -s subjectid -g groupid -c "TC-HC" -k -x -o $T/r1
# -k -u together must NOT error
mkdir -p $T/r2
bash train_class.sh -i data/leakage_canary/canary_data/canary_group.csv \
  -s subjectid -g groupid -c "TC-HC" -k -u -x -o $T/r2
```

## D1 follow-up: root cause identified (2026-12-02, forensic re-examination)

The D1 residual above is a **misdiagnosis**: R did not hard-terminate. The R5 run
(`connectivity_ml.sh -k -x` on `canary_conn_group.mat`) completed all 10 outer
folds of the nested CV and exited through the designed `fs_failure` path
(`R_files/cv_ml_svm.R:184-196`: the error handler sets `error_flag` and `quit()`s
before the model is saved; the shell then fails at the model-file check,
`connectivity_ml.sh:271`). Total wall time was 1m44s. The failure is fully
recorded in `$T/r5/OUTPUT/canary_conn_group_svm_results.txt`:
`Error in nested_cvfs_func(i): task 3 failed - "No statistically significant
features found. Try running with larger uni.alpha value, or univariate.fs =
FALSE."`

Evidence:

1. **The exit is the designed fs_failure path.** The console log shows the
   "CV-rRF-FS-SVM feature selection step failed" message and the `fs_failure`
   token, then the shell's model-file check fails. No signal, no timeout, no
   lost process.
2. **All 10 outer folds ran, not ~6.** `foreach(..., .errorhandling = "stop")
   %do%` (verified empirically: with a failure at iteration 3, iterations 1, 2,
   4 and 5 all run before the error is thrown) runs every iteration and reports
   only the *first* failure after the loop completes. Folds 4-10 therefore ran
   after fold 3's screen failure. The "after outer fold ~6/10" reading came from
   the last FS artifacts on disk (`svm_nested_iter_{5,6}.*`): folds 7-10 produced
   no artifacts because they stopped at the univariate screen, before
   `rbioFS_rf_initialFS` writes anything.
3. **No crash report exists** (`~/Library/Logs/DiagnosticReports/`, including
   `Retired/`): a native segfault in R would have left an `.ips` file.
4. **No OOM.** `PSETTING=FALSE` (no `-p` flag) means the nested CV ran
   single-process and fully sequential (`%do%` throughout); the whole pipeline
   took 1m44s.

Root cause (RBioFS, in-fold univariate screen): in `rbioClass_svm_ncv_fs_v3` and
the base/v2/legacy twins (`git_RBioFS/RBioFS/R/rbioClass_svm.R:663,1270,1868`,
`R/legacy.R:328`):

```r
if (uni.fdr) {
    sig_idx <- which(cv_fit_dfm$adj.P.Val <= uni.alpha)
    if (length(sig_idx) < 1) pcutoff <- uni.alpha
    else pcutoff <- max(cv_fit_dfm$P.Value[sig_idx])
}
uni_sig_fs <- cv_fit_dfm[which(cv_fit_dfm$P.Value < pcutoff), "feature"]
```

When **exactly one** feature passes FDR, `pcutoff` equals that feature's own raw
P, and the strict `<` excludes it, so zero features are selected and the fold
stops. The group canary is a deliberately weak signal (16-bit subject
fingerprint over 120 edges), so "exactly one FDR survivor per fold" is the norm
there. Per-fold replication (seed 1, same package internals) matches the R5 log
10/10:

| fold | FDR pass | selected | R5 log |
|---|---|---|---|
| 1, 2 | 3 | 2 | `initialFS` -> randomForest C error (caught, fallback to all features) |
| 3, 4, 7, 9, 10 | 1 | 0 | silent stop at the screen (fold 3 = the reported error) |
| 5, 6 | 0 | 15, 18 | FS completed (artifacts + `Done!`) |
| 8 | 2 | 1 | `initialFS` -> "only one feature detected" (caught) |

The designed `-u` canary (U1, `canary_conn_uk.mat`, stronger signal) passes
because its folds do not land on the edge, which is why the path looked healthy
in the 2026-11-30 conn canary suite and failed in R5.

Secondary defects found in the same forensics (fix details in
`docs/sessions/session-20261202-d1_root_cause_and_fix_plan.md`):

- randomForest C-level `cptable` error on p=2 feature sets (folds 1-2); caught
  by the per-fold tryCatch (fallback = all features) but should be guarded.
- Deferred error propagation in the outer FS loop: a fold-1 failure still runs
  folds 2-10 first, wasting compute and producing logs that read like progress
  past the failure point.
- The same pcutoff edge in this repo's `R_files/univariate*.R` screens
  (plots/`_w_prior.csv`-only since the 2026-11-26 audit, so low severity).
- The `CVUNI=FALSE` baseline slowness (>15 min on this canary; nofs conn canary
  8h23m) remains a separate pre-existing performance issue, not part of D1.
