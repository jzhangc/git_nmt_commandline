# NMT Repository Guidelines

## Repo overview
- **Bash + R CLI application** for machine learning on neuroimaging connectivity and 2D tabular data.
- Root `.sh` files are the main entry points; `R_files/*.R` contain the ML logic; `scripts/` handles init/validation; `src/` holds utils, global vars, and per-module help/var definitions; `docs/` holds workflow diagrams; `docs/sessions/` holds session notes and summaries.
- `z_legacy/` contains deprecated versions with `legacy_` prefix — do not modify unless asked to restore old behavior.
- `data/` contains sample data, test scripts, and `z_archive/` (archived old versions from early 2026).

## Root scripts (entry points)
- `train_class.sh` — classification training pipeline (CV-only + regular modes)
- `train_reg.sh` — regression training pipeline (CV-only + regular modes)
- `connectivity_ml.sh` — connectivity (3D .mat) classification training
- `connectivity_ml_reg.sh` — connectivity (3D .mat) regression training
- `predict_class.sh` — classification inference on new data (needs a pre-trained model)
- `connectivity_predict.sh` — connectivity inference on new data
- `zzz` — shared sourcing file for all scripts

## Running scripts
- All scripts run from the repo root: `bash train_class.sh -i data.mat -a annotation.csv -s sampleID -g groupID -n nodes.csv -d nodeID -r region -c "b-a"` (example).
- Every script sources `./zzz`, `./src/global_var`, a `help_var_<module>_<type>` (no `.sh` extension), `./src/utils`, and a `scripts/sys_init_<type>[_conn][2d].sh` to set flags and defaults.
- R is required (`Rscript`). The first run checks and installs missing R packages automatically.

## Config files
- Pass a custom config via `-m <path>`. Templates live in `config_file_templates/`: `config_template_for_classification`, `config_template_for_classification_connectivity`, `config_template_for_reg`, `config_template_for_reg_connectivity`, `config_template_for_pred_classification`; plus `ptsd_mtbi_multiclass_power_command` and `sample_command` as example configs.
- If no config is supplied (or a required variable is missing), defaults are set in `scripts/config_init.sh` / `scripts/config_init_reg.sh` / `scripts/pred_config_init.sh`.
- Config key names match shell variable names (e.g. `svm_cv_cross_k=10`, `minmax_norm=TRUE`).

## Flag conventions (critical — unlike most languages)
- **In shell scripts, `0` means true and `1` means false** (reverted convention). All flag variables (`XFLAG`, `LFLAG`, `UFLAG`, `CONF_CHECK`, `PSETTING`) follow this. (`KFLAG` was removed 2026-11-30 when `-k` became a deprecated alias of `-u`.)
- `-u`: the primary option for univariate prior knowledge. The univariate screening runs **inside each nested CV fold** (RBioFS `univariate.fs`, i.e. `CVUNI=TRUE`) on the raw `_2D.csv` in **all four training pipelines** (classification + regression, 2D + conn) — leakage-proof. The old whole-dataset `_w_prior.csv` pre-filter (which selected features using test-set labels) is no longer fed to the ML step; `univariate*.R` still runs for its plots/tables.
- `-k`: **deprecated alias of `-u`** (kept for backward compatibility only; prints a WARNING at runtime). Original `-k` = whole-dataset univariate pre-filter (leaked test-set labels into feature selection). Since the 2026-11-26/30 leakage audits, `-k` behaves exactly like `-u` in every pipeline, so it is redundant and scheduled for removal.
- `-x`: cross-validation only mode (no train-test split outside CV). `-x` on means CV-only mode.
- `-l`: no feature selection (`nofs`) mode. `-l` on means skip feature selection.
- `-m <config>`: optional custom config file path.
- `-o <dir>`: optional output directory (default: `.`).

## Output structure
- Scripts create `${OUT_DIR}/LOG/` (log files for shell + R) and `${OUT_DIR}/OUTPUT/` (results).
- Prediction scripts use `${OUT_DIR}/PREDICTION/` and `${OUT_DIR}/PREDICTION_LOG/`.
- Key classification outputs: `*_2D.csv`, `*_w_prior.csv`, `*_final_svm_model.Rdata`, `*_svm_results.txt`, `*_final_plsda_model.Rdata`, `*_plsda_results.txt`.
- Key regression outputs: `*_2D.csv`, `*_final_svr_model.Rdata`, `_svm_results.txt`, `*_plsr_results.txt`.
- A `.Rplots.pdf` artifact may be left by ggplot2's ggsave — it is auto-cleaned by the scripts.
- Leak-free transform artifacts: `<file>_data_processing_config.RData` (emitted by the 4 input-processing scripts; carries `MINMAX_NORM` / `ZSCORE_STAND` flags) and the `dat_transform_param` object persisted inside every model RData (`*_final_svm_model.Rdata` / `*_final_svr_model.Rdata`).

## Data transformation (leak-free)
- **Principle:** fit the per-feature min-max / z-score transform on the **training set only**, then apply the *same* fitted parameters to the test set and to prediction data. Never re-fit on data the model has not seen as training.
- **Input-processing scripts are raw**: `input_dat_process*.R` / `reg_input_dat_process*.R` no longer transform. They write a **raw** `_2D.csv` and a `_data_processing_config.RData` (flags only). Univariate / `_w_prior.csv` therefore runs on raw data.
- **Regular ML scripts** (`ml_svm*`, `reg_ml_svm*`): after the existing train/test split (group-aware: all rows of a repeated `sampleid` stay on one side), call `load_dat_process_config()` then `transform_train_test()` (fit on train, apply to train + test); persist `dat_transform_param` in the model RData. The final-CV estimate (`svm_m_cv`) is computed by `group_aware_svm_cv()` (in `dat_transform.R`): outer folds keep `sampleid` groups intact and the transform is fit on each fold's training rows only (raw data in).
- **CV-only scripts** (`cv_ml_svm*`, `cv_reg_ml_svm*`): the nested CV (`rbioClass_svm_ncv_fs_v3`) receives the **raw** data with `sampleIds` (group-aware outer folds) and `center.scale=TRUE` + `zscore`/`minmax` flags, so the transform is fit **per outer fold** on the fold's training rows only. The final model is fit on the whole dataset (all data = its training set): a whole-dataset transform is applied right before model fitting, and `dat_transform_param` (whole-set fit) is persisted for prediction. The final-CV estimate uses `group_aware_svm_cv()` on the raw data as in regular mode.
- **Prediction scripts** (`pred_dat_process*`): load the model RData and call `apply_dat_transform()` on the new batch using the training-fit `dat_transform_param` — **no re-fit** (columns matched by name).
- **Reference:** `docs/project_workflow.svg` (generated from `docs/project_workflow.dot`) and `docs/sessions/session-20261016-data_transform_leakage.md`.
- **Leakage status (after the 2026-11-26/28 audit; conn audit 2026-11-30; `-k` deprecation 2026-11-30; regression CV audit 2026-12-06; PLS-DA/PLSR validation leak fix 2026-12-09):** the CV-only PLS-DA/PLSR validation leak (residual R1) is FIXED (RBioFS 0.8.5-20261209): the validation CV uses per-segment center+scale fit on each segment's training rows only; the repo scripts pass raw features (`svm_m$inputX`) to `rbioClass_plsda`/`rbioReg_plsr` (no whole-dataset pre-z-score); the whole-dataset transform applies to the final model fit only (all data = its training set). The full classification + regression SVM/PLS paths are now all leakage-proof and group-aware. The **classification** SVM path (nested CV, final CV, final model, prediction) is fully leakage-proof and group-aware. The **regression** SVM path is now fully leakage-proof AND group-aware (since 2026-12-06): nested CV runs `rbioClass_svm_ncv_fs_v3` with `sampleIds` (group-aware outer folds) in both regular and CV-only modes; `svm_m_cv` runs `group_aware_svm_cv()` on raw data (per-fold transform fit; regression-aware — the `accuracy` fields hold per-fold RMSE, `metric = "rmse"`); in CV-only mode the whole-dataset transform is applied only after the nested CV, right before the final-model fit. D1 (conn CV-only with `CVUNI=TRUE`, formerly reported as a hard R termination mid nested CV) was resolved 2026-12-02: no hard termination occurred; the failure was the designed `fs_failure` exit path triggered by the RBioFS pcutoff boundary bug (strict `P.Value < pcutoff` excluded the sole FDR survivor), fixed in RBioFS 0.8.3-20261202 and mirrored here in `R_files/univariate*.R` — see `docs/sessions/session-20261202-d1_root_cause_and_fix_plan.md`. See `docs/sessions/session-20261128-leakage_group_awareness.md` and `docs/sessions/session-20261206-reg_nested_cv_group_awareness_implementation.md` (canary suite in `data/leakage_canary/`, regression entries RG1-RG3 in `run_canaries.sh`).

## R files
- `r_dependency_check.R` — checks and installs missing R packages (runs at script startup).
- **Classification**: `input_dat_process.R`, `univariate.R`, `ml_svm.R`, `ml_svm_nofs.R`.
- **Classification 2D**: `input_dat_process_2d.R`, `univariate_2d.R`.
- **Classification CV/PLS-DA validation**: `cv_ml_svm.R`, `cv_ml_svm_nofs.R`, `plsda_val_svm.R`, `cv_plsda_val_svm.R`.
- **Regression**: `reg_input_dat_process.R`, `reg_input_dat_process_2d.R`, `reg_univariate.R`, `reg_univariate_2d.R`, `reg_ml_svm.R`, `reg_ml_svm_nofs.R`, `cv_reg_ml_svm.R`, `cv_reg_ml_svm_nofs.R`, `cv_reg_plsr_val_svm.R`, `reg_plsr_val_svm.R`.
- **Prediction**: `pred_dat_process.R`, `pred_dat_process_2d.R`, `pred_classif.R`.
- **Data transform (shared helper)**: `dat_transform.R` — leak-free min-max/z-score. Source it (do not `require`); it provides `fit_dat_transform`, `apply_dat_transform`, `transform_train_test`, and `load_dat_process_config`.
- **Test stubs**: `test.R`, `test2.R` (do not rely on their behavior).
- **Experiments**: `experimental.R` (do not rely on its behavior).
- Dependency check logs: `${OUT_DIR}/LOG/R_check_R_<date>.log` and `${OUT_DIR}/LOG/R_check_shell_<date>.log`.
- Processing logs (written to `${OUT_DIR}/LOG/`): `processing_R_log_<date>.log` and `processing_shell_log_<date>.log`.

## Script naming pattern
- `<task>_<type>[_2d][_conn]` where:
   - `train_*` = training pipelines (classification/regression)
   - `connectivity_ml_*` = connectivity-specific training
   - `predict_*` = inference on new data (needs a pre-trained model)
   - `*_2d` = 2D tabular input (not 3D .mat connectivity)
   - `*_conn` = connectivity (3D .mat) input
- The `-x` flag toggles CV-only vs regular mode within each script (no separate `_x` scripts).
- The `-l` flag toggles no-feature-selection mode (merged from legacy `*_nofs` scripts).

## Common pitfalls
- Setting a flag variable by hand in the shell: `UFLAG=1` means univariate prior knowledge is **off**, not on. (`KFLAG` no longer exists after the 2026-11-30 deprecation of `-k`.)
- `minmax_norm=TRUE` and `zscore_standardization=TRUE` together is equivalent to `zscore_standardization=TRUE` only — one will be silently overridden.
- Running R scripts directly (not as a wrapper script) will skip flag parsing, config loading, directory setup, and dependency checks.
- Output files depend on the `-x` / `-l` combination for naming. Running with different flag combos produces differently-named model files.
- All scripts expect to be run from the repo root (they use relative paths like `./R_files/`, `./src/`, `./scripts/`).

## Session notes
- Session notes and summaries live in `docs/sessions/` (moved from `docs/` on 2026-12-11).
- Naming convention: `session-YYYYMMDD-topics.md`, where `YYYYMMDD` is the session date and `topics` is an underscore-separated list of the main topics discussed (e.g. `session-20261128-leakage_group_awareness.md`).
- Reference them from other docs and code as `docs/sessions/<filename>`.
- README convention: updates to session summaries/files (additions, renames, annotations) are NOT tracked in the main `README.md` version history; session files stay in `docs/sessions/` regardless. The 2026-12-13 README.md sweep removed the historical "Session summaries added" bullets.

## Version history conventions (README.md)
- The version history section of `README.md` starts with an `ICEBOX` entry: a placeholder for future updates not yet ready for release, indicating changes still in development and possibly not stable or fully tested.
- `ICEBOX` exists only on the `nightly` branch and is always the topmost entry in the version history section.
- `ICEBOX` is not a release version and must not be used in production.
- Version-bump entries are dated `A.A.A-YYYYMMDD`, where `A.A.A` is the current version (e.g. `0.5.3-20261215`), and follow the existing format (module-update categories with bullet items); they record substantive changes only, per the session-notes convention above.
- README convention: updates to `AGENTS.md` are also NOT tracked in the main `README.md` version history.

## Development
- No formal test suite exists. `R_files/test.R` and `R_files/test2.R` are placeholder stubs.
- `R_files/experimental.R` is for experiments — do not rely on its behavior.
- To add a new script variant, mirror the structure of an existing main script: source the right `help_var_*` (no `.sh` extension), set `R_SCRIPT_FILES`, call `scripts/sys_check.sh`, then `scripts/config_init.sh`.
