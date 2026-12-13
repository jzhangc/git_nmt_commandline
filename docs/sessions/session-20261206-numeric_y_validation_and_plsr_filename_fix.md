# Early numeric-y validation for the regression pipelines: implementation, plus PLSR filename fix

Date: 2026-12-06 (implementation started 2026-12-05)
Scope: `R_files/reg_input_dat_process_2d.R`, `R_files/reg_input_dat_process.R`,
`train_reg.sh`, `connectivity_ml_reg.sh`, `README.md`.
Origin: implements the plan in
`docs/sessions/session-20261205-numeric_y_validation_plan.md`, which assessed the
"Recommendation (not done, out of scope)" residual from
`docs/sessions/session-20261130-k_option_deprecation.md` (Verification Round 3, run R7).
During verification, a pre-existing PLSR filename bug in `connectivity_ml_reg.sh`
was discovered (V5) and fixed in the same session. No other code was changed.

## Feasibility assessment

The plan was verified against the current tree before any edit: all four
insertion points matched the plan's line references exactly (the `single_value`
blocks at `reg_input_dat_process_2d.R:45-48` and `reg_input_dat_process.R:61-64`;
the token chains at `train_reg.sh:42-51` and `connectivity_ml_reg.sh:42-54`).
The token-and-elif pattern, the `sed -n "1p"` first-stdout-line contract, and the
scratch reproduction data (`data/2_tabular/working_el_rev2_effort.csv`, 173 rows,
`effort` = none/low/medium/high) all exist as documented. Verdict: fully
feasible; implemented as planned with zero deviations.

## Changes

### 1. Early numeric-y validation (per plan, verbatim)

- `R_files/reg_input_dat_process_2d.R`: new gate after the `single_value` block,
  before the `y` extraction:

  ```r
  if (!is.numeric(raw_csv[, DAT_PROCESS_CONFIG$Y_VAR])) {
    cat("non_numeric_y")
    quit()
  }
  ```

- `R_files/reg_input_dat_process.R`: same gate against `annot` (this processor
  reads y from the annotation csv).
- `train_reg.sh`: new `elif [ "$group_summary" == "non_numeric_y" ]` branch
  after `single_value`, red error on stderr, `exit 1`.
- `connectivity_ml_reg.sh`: same branch, wording adjusted to "in the
  annotation file".
- `README.md`: changelog entry under `0.5.x-20261205` (the date the change was
  made; latest slot at the time).

Check order is preserved: `none_existent` → `na_values` → `single_value` →
`non_numeric_y`, so existing diagnostics keep priority.

### 2. PLSR model filename bug in `connectivity_ml_reg.sh` (discovered by V5, user-approved fix)

Symptom: a full conn-regression run (V5, ~20 min) died at the very last stage
with `ERROR: Final PLSR model file not found. Program terminated.`, even though
the PLSR step had saved its model successfully.

Root cause: `connectivity_ml_reg.sh:313,315` (a copy-paste from the
classification-era naming) check for `*_final_plsda_model.Rdata`, while
`R_files/reg_plsr_val_svm.R:218` and `R_files/cv_reg_plsr_val_svm.R:219` save
`*_final_plsr_model.Rdata` (and `cv_only_*_final_plsr_model.Rdata`).
`train_reg.sh:293,295` already had the correct `final_plsr_model` name, which is
why only the conn path was affected.

Fix: `final_plsda_model` → `final_plsr_model` in both branches, plus the
display line 321 "Additional PLS-DA analysis results" → "Additional PLSR
analysis results" (the file is `_plsr_results.txt`; matches `train_reg.sh:313`).
`README.md`: changelog entry under a new `0.5.x-20261206` slot (fix date).
Note: the version string in `zzz` was not bumped (0.5.x-20261205) — that is a
separate user-managed step per repo convention.

## Verification

Scratch dir: `/private/var/folders/h0/y9lck4c90jzgw8k3xs0h6zlc0000gn/T/opencode/nycheck/`
(`v2_logical.csv` = effort replaced by TRUE/FALSE; `v3_ordinal.csv` = effort
encoded none=0/low=1/medium=2/high=3; `v4_annot_cat.csv` / `v5_annot_num.csv` =
canary annot with categorical / numeric `y` column, 160 rows matching
`canary_conn_transform.mat` 16x16x160).

| # | Check | Result |
|---|-------|--------|
| Syntax | `bash -n` both entry scripts; `Rscript parse()` both processors | PASS |
| V1 | Negative 2D: categorical y (`effort`) | PASS: exit 1 in 7 s; red error on stderr; first line of `LOG/processing_shell_log_*.log` is `non_numeric_y`; 0 files in `OUTPUT/` |
| V2 | Negative 2D: logical y (TRUE/FALSE) | PASS: exit 1 in 5 s; `non_numeric_y` token; 0 files in `OUTPUT/` (proves predicate covers logical, not just character) |
| V3 | Positive 2D: ordinal-encoded y (0/1/2/3) | PASS: exit 0, full green run (2 h 31 m, PLSR perm 999); `non_numeric_y` appears 0 times; `v3_ordinal_2D.csv` and `v3_ordinal_final_svr_model.Rdata` written |
| V4 | Negative conn: categorical-y annot | PASS: exit 1 in 5 s; annotation-file wording on stderr; `non_numeric_y` token; 0 files in `OUTPUT/` |
| V5 | Positive conn: numeric-y annot | PASS (gate): `non_numeric_y` never appears; full pipeline ran 19 m 57 s (univariate, 10-fold nested CV, final SVR, PLSR). Initially failed only on the pre-existing PLSR filename check (section 2); after the fix the checked file (`canary_conn_transform_final_plsr_model.Rdata`, 37 KB) is proven present in `OUTPUT/`, and the check is a plain existence test, so the run now completes. The 20-min pipeline was not re-run solely to re-prove the last file check |
| V6 | Order preserved: `-y nonexistent_col` | PASS: still `none_existent` error (5 s, exit 1) |

## Working-tree notes

- `docs/dev_rompts.md` appears deleted in `git status` from before this session;
  not touched.
- Nothing committed (per instructions).

## Residuals (unchanged, out of scope)

- Regression nested-CV group-awareness (`rbioClass_svm_ncv_fs` row-level outer
  folds; `group_aware_svm_cv()` application) — per
  `docs/sessions/session-20261205-numeric_y_validation_plan.md` "Out of scope".
- CV-only PLS-DA validation leak (`cv_plsda_val_svm.R` whole-set z-score).
- Missing regression canary suite: a categorical-y negative canary would be a
  natural follow-up, and the V5 PLSR filename failure would have caught it had a
  regression canary existed.
- Adjacent (not fixed, not in this scope): V5 stdout prints "SVM model file:
  ..._final_svm_model.Rdata" as a label while the saved model is
  `*_final_svr_model.Rdata` — cosmetic label mismatch in the PLSR validation
  display of the conn-regression path. (Assessed 2026-12-12: still open, and the
  same defect also exists in `train_reg.sh:239`; fix plan and implementation
  prompt in
  `docs/sessions/session-20261212-svr_model_label_assessment_and_fix_plan.md`.)
