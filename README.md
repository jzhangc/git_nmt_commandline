# Neuro-ML-tools (NMT)

Neuro-ML-tools (NMT): A bash application for automating machine learning analysis for neuroimaging connectivity and vectorized 2D tabular data

![NMT Workflow](docs/project_workflow_v2.png)

Please cite the following if you are to use this application:

      Zhang J, Wong SM, Richardson DJ, Rakesh J, Dunkley BT. 2020. Predicting PTSD severity using longitudinal magnetoencephalography with a multi-step learning framework. Journal of Neuro Engineering. 17: 066013. doi: 10.1088/1741-2552/abc8d6.
      Zhang J, Richardson DJ, Dunkley BT. 2020. Classifying post-traumatic stress disorder using the magnetoencephalographic connectome and machine learning. Scientific Reports. 10(1):5937. doi: 10.1038/s41598-020-62713-5.
      Zhang J, Hadj-Moussa H, Storey KB. 2016. Current progress of high-throughput microRNA differential expression analysis and random forest gene selection for model and non-model systems: an R implementation. J Integr Bioinform. 13: 306. doi: 10.1515/jib-2016-306.

## Version History

    - ICEBOX
      - Prediction module updates
        - Prediction module for regression model added

      - SVM module updates
        - Make the PLS-DA/PLSR validation step honor the minmax_norm config knob, currently silently ignored (the default minmax_norm=TRUE never reaches the PLS step). 
          - Phase B: RBioFS also needs to be updated for this: per-segment min-max inside the validation CV, replacing the designed minmax + CV/LOO error guard. Phase C (this repo, user-visible): wire the _data_processing_config.RData flags into the four PLS validation scripts; validation metrics (ncomp selection, permutation p-values, AUC inputs) will change for every default run, so it needs an explicit go-ahead.

    - 0.5.3-20261218
      - Prediction module updates
        - Phase 3 (prediction-path correctness): prediction features are now matched to the model by its persisted feature list (model order), not by input CSV column order - the RBioFS predict path feeds newdata positionally, so a permuted-column input CSV previously produced wrong probabilities silently (R-M11); as a side effect data_subset.csv column order now follows the model's feature order. Single-feature models are predictable again: both the feature subset and the per-sample slices keep drop=FALSE, so single-column data no longer degrades to a vector the predict step rejects (N-P3-1)
        - Phase 3: missing transform provenance now fails loudly instead of silently skipping the train-time transform: if the model RData carries no dat_transform_param while the merged training config requested a transform (or the config is absent and provenance is unverifiable), prediction stops with an actionable error; a legitimately untransformed model (both flags FALSE) proceeds with a NOTE. New pred-config variable allow_untransformed_pred=TRUE opts out with a loud warning (logged to PREDICTION_LOG) for users knowingly running legacy/manual-merge models (M-F10/R-M14, decision D1). Models not produced through the training shells no longer crash at an unconditional DAT_PROCESS_CONFIG dereference (R-M14)
        - Phase 3: the inert newdata_centre_scale pred-config knob is removed (it was parsed and never referenced; re-centering newdata with the training parameters remains always-on via the package's center.scale.newdata=TRUE default). Old pred-configs that still set it keep sourcing fine - the extra variable is ignored (M-F5/R-M10). Config templates changed
        - Phase 3 pred-shell/CLI hygiene: the -s/-a sentinel checks now run after their assignments (previously dead code on the empty pre-assignment value); the two help texts document their own script's flow (the 2D help no longer shows -a/.mat, the conn help includes -a); connectivity_predict.sh validates the mandatory -a at the shell layer instead of passing an empty path into R; -p is validated as a positive integer in both pred shells; -b error-message typos fixed (S-M1/S-M2/S-H2/S-L2/S-L4)

      - Other
        - Phase 3: merge_rdata now checks the inline Rscript exit status and aborts the training pipeline with a red error (naming the merge log) instead of printing "Done!" and continuing with an unmerged model - a failed merge previously cascaded into silently wrong predictions (S-M8); regression callers (train_reg.sh, connectivity_ml_reg.sh) benefit without file changes
        - Phase 3: input_dat_process_2d.R quits after emitting the contrast_none_existent sentinel (the conn twin already did), so the shell's exact-match check fires deterministically; pre-fix, a bad contrast could complete the whole training run as a false success (R-L1/B-N4)
        - Phase 3 canary entries PC1-PC6 added to data/leakage_canary/run_predict_smoke.sh (feature-order invariance + single-feature predict, transform provenance incl. the allow_untransformed_pred opt-out, conn mandatory -a, pred CLI hygiene, merge_rdata status, contrast sentinel), each demonstrated red on the pre-fix tree and green after its fix commit

    - 0.5.3-20261215 - 0.5.3-20261218
      - Prediction module updates
        - Prediction pipelines runnable end-to-end again: fixed the source-time syntax error in scripts/pred_config_init.sh (S-C2); PREDICTION/ and PREDICTION_LOG/ are now created by scripts/sys_check.sh for both prediction entry points, with APP_NAME wired into connectivity_predict.sh (S-C1); the literal "MODEL_FILE" bug in connectivity_predict.sh replaced with $MODEL_FILE (S-H1)
        - False-success guards: both prediction shells now capture the R exit status around every Rscript | tee call (pipefail-based) and exit 1 with a real error on failure or empty output, before any success banner (R-C1)
        - -o now auto-creates a missing output directory (mkdir -p with a one-line note) instead of silently falling back to "." (S-L10 slice)

      - SVM module updates
        - -l (nofs) models persist svm_rf_selected_features; pred_classif.R falls back with a warning for legacy models that lack the field (R-C1)
        - Absolute-path resolution before setwd across the whole RES_OUT_DIR family (11 R scripts, including the two PLS-DA/PLSR validation scripts): relative -o no longer breaks input processing or model loading with doubled ./OUTPUT/./OUTPUT paths (R-H1)
        - Single-feature datasets no longer crash the feature-selection training runs: missing save-list objects initialized in cv_ml_svm.R (R-H2), rbioUtil_fscount_plot guarded against NULL (M-F7/R-H6), dat_transform_param pre-initialized in cv_ml_svm.R (R-H3, partial), plus three single-feature blockers found by the new smoke harness: single-column drop=FALSE in input_dat_process_2d.R, a bare SVM_PERM_METHOD reference in ml_svm.R, and an unguarded training-data hcluster block in ml_svm.R
        - Phase 2 (silent-correctness) batch: the final-model rbioClass_svm() fits in all four classification ML scripts now receive sampleIds, so internal tuning/CV accuracy is group-aware for repeated sampleids (M-F1); because e1071mc ignores sampleIds on its single-core path, n_cores is forced to >= 2 whenever repeated sampleids exist (unique-id behavior unchanged). Reported internal-CV accuracies and tuned parameters may change (now honest). A results-file warning states that permutation refits remain row-level until RBioFS forwards sampleIds into rbioClass_svm_perm (B-N5, package follow-up), and that bootstrap tuning cannot be group-aware (D3)
        - Phase 2: the regular-mode nested CV now consumes raw features with explicit zscore/minmax/center.scale flags derived from the fitted transform, mirroring the CV-only twin's leak-free contract (M-F2/R-M16). The zscore + log2_trans + -u combination no longer dies into fs_failure by package design; reported nested-CV numbers may change
        - Phase 2: sentinel errors reach the shell: fs_failure and conflicting_sampleid are emitted on stdout after the sink closes and train_class.sh/connectivity_ml.sh detect them by line-grep with actionable red banners; conflicting_sampleid is now checked in all modes (previously skipped in -l), and connectivity_ml.sh gained the missing conflicting branch and full error text (S-M9/N-P2-1, S-L7 parity slice)
        - Phase 2: nofs script hardening: the single-feature -l crash on a bare SVM_PERM_METHOD reference is fixed (B-N3), AUC error handlers use global assignment (R-H4), nofs ROC blocks are tryCatch-guarded so the model still saves (R-M3), and every save()-list object is pre-initialized on all paths in all four ML scripts (R-M4/M-F8)
        - Phase 2: per-class CV AUCs are extracted by class NAME instead of position, fixing label scrambling when a fold's ROC object has reduced class levels; group_aware_svm_cv no longer forces full-dataset class levels onto fold-training rows, so a fold missing a class yields NA instead of scrambled labels (M-F3/B-N6)
        - Phase 2: single-feature feature lists exclude sampleid (svm_rf_selected_features persisted by the two FS scripts now matches the nofs writers' Phase 1 wording; the PCA PC-count clamp in prediction no longer counts sampleid as a feature) (R-H5)
        - Phase 2: random_state=0 is now a legal seed (previously 0 was silently treated as FALSE/unseeded); empty/non-numeric values mean unseeded instead of erroring; the two classification config templates' comments updated. Regression templates and scripts are unchanged (same falsy-zero pattern recorded as a regression-track backlog item) (B-N11)
        - Package follow-up closure (Phase 2 items 1-4): with RBioFS 0.8.4-20261218 installed, the rbioClass_svm_perm permutation null is group-aware for repeated sampleids (ids resolve from the model's persisted $sampleIds; no call-site change), and the SHAP step tolerates randomState = 0/NA; with e1071mc 1.7-20-20261218 installed, empty CV test folds in the group-aware path no longer crash (per-fold NA + one warning). The two "not group-aware" results-file warnings in the four classification ML scripts (B-N5/D3) are re-gated to RBioFS < 0.8.4.20261218 installs only; the package now emits the boot-tuning and unique-IDs < svm.cross.k caveats itself. Expected behavior change for repeated-sampleid runs: permutation p-values differ from pre-fix runs (the null is group-aware now, by design)

      - Other
        - Phase 2 canary entries GC1-GC7 added to data/leakage_canary/ (group-aware tuning, raw nested CV, AUC label correctness, nofs single-feature, seed-zero determinism, both sentinel channels), each demonstrated red on the pre-fix tree and green after its fix commit; the canary harness tree is now tracked in git

    - 0.5.2-20261213
      - SVM module updates
        - RBioFS dependency: the rbioReg_plsr_perm() verbose-branch bug is fixed in RBioFS 0.8.4-20261213: the verbose progress message (verbose defaults to TRUE) referenced an unbound perm.method name, so any default call of the exported function errored with "object 'perm.method' not found" before running a single permutation; the fix binds perm.method <- "by_y" locally (the function implements label permutation only) and clears the corresponding R CMD check NOTE
        - No code or behavior change in this repo: both regression PLSR-validation callers (reg_plsr_val_svm.R, cv_reg_plsr_val_svm.R) pass verbose = FALSE and are unaffected; end-to-end canary RG1 re-verified after the fix (exit 0, honest group-aware final-CV RMSE 1.1603)
        - RBioFS dependency: pre-fix RData perm compatibility fixed in RBioFS 0.8.4-20261214: the PLS-DA/PLSR permutation tests now warn when run against a pre-fix saved model (its stored whole-dataset-leaky validation statistic would otherwise be compared against an honest per-segment perm null, giving silently uninterpretable mixed-protocol p-values), and the perm refits now pass the stored method (oscorespls for repo-saved models) instead of silently using the package default simpls
        - No code or behavior change in this repo for the above: the four PLS validation callers need no change, and freshly saved (post-fix) models are unaffected (no warning; identical refit method)

      - Other
        - docs/dev_prompts.md extended with the 20261213 prefix-RData compat assessment/verification, the 20261214 assessment of the 20261210 min-max-inside-CV comment, and the 20261213/20261214 version-bump prompts

    - 0.5.2-20261212
      - Other
        - Cosmetic fix: the regression PLSR-validation banner (train_reg.sh, connectivity_ml_reg.sh) and the "Final SVM model saved to file" lines in the four regression R scripts now print the actual saved SVR model filename (correct _final_svr_model.Rdata suffix and cv_only_/nofs_ prefixes) instead of hardcoded _final_svm_model.Rdata names; display-only, no analysis behavior changed. This closes the label-mismatch residual recorded in docs/sessions/session-20261206-numeric_y_validation_and_plsr_filename_fix.md
        - Cosmetic fix (classification, same defect class): the PLS-DA-validation banner (train_class.sh, connectivity_ml.sh) now prints the actual saved SVM model filename via $svm_model_file instead of a hardcoded bare _final_svm_model.Rdata name (previously ignored the cv_only_/nofs_ prefixes in -x/-l modes), and the "Final SVM model saved to file" lines in cv_ml_svm_nofs.R and ml_svm_nofs.R now match their save() filenames (cv_only_nofs_/nofs_ prefixes); display-only, no analysis behavior changed
        - docs/dev_prompts.md extended with the 20261212 assessment/verification and version-bump prompts

    - 0.5.2-20261210
      - SVM module updates
        - A bug fixed for the connectivity regression pipeline (connectivity_ml_reg.sh): the flag-parsing getopts string in scripts/sys_init_reg_conn.sh was missing "l" and "x", so every -l (nofs) and -x (cv-only) invocation terminated with "ERROR: Invalid option" before any analysis ran; the string now matches the sibling initialisers (kuxl...)
        - e1071mc dependency: group-aware regression fold assignment now requires e1071mc >= 1.7-19, which fixes an empty-fold bug in .svm_mc_group_folds_greedy() (with signed group means the greedy pass could leave folds unassigned; tune() then fit a 0-row training set and e1071::predict.svm() failed with "Model is empty!"). Found via the new regression-connectivity canary; the fix is inert for all previously working fold assignments (bit-identical)

      - Other
        - Regression connectivity canary added, closing the conn-regression leakage-canary coverage gap: make_canaries_conn.R gains canary_conn_reg_group.mat (40 subjects x 4 slices, continuous subject-level outcome = subject effect sd 1 + within-slice noise sd 0.25, 16-bit subject fingerprint on edges 1:16) with a parallel annotation (annot_conn_reg.csv), and the new runner run_canaries_conn_reg.sh drives connectivity_ml_reg.sh with RG1R (cv-only -l), RG2R (cv-only -u) and RG3R (regular) entries; verified honest final-CV RMSE 0.93-1.04 (theoretical ~1.03) vs ~0.25 for a row-level leaking fold assignment
        - Stale pre-change -k/_w_prior.csv wording cleaned up in the local scratch data/test_util.sh and the generated data/docs/*.html workflow docs (untracked local files)

    - 0.5.2-20261209
      - SVM module updates
        - Behavior note: validation RMSEP/adjCV values and therefore occasionally the selected ncomp (plsda_m_optim) change by design (honest per-segment transform); final model coefficients, score/VIP plots and AUC values are unchanged (verified old-vs-new: coefficients equal within 1e-12; absolute predict() values gain the one-hot column-mean intercept, a constant per-class shift that leaves ranks/AUC untouched)
        - The CV-only PLS-DA/PLSR validation leak (residual R1, carried since the 2026-11-28 audit) is fixed via RBioFS 0.8.5-20261209: the validation CV (RMSEP curve for ncomp selection and the permutation-test statistic) now uses per-segment center+scale fit on each segment's training rows only, instead of the whole-dataset z-score used as-is; cv_plsda_val_svm.R / cv_reg_plsr_val_svm.R no longer pre-z-score and pass the raw svm_m$inputX to the package, while the whole-dataset transform still applies to the final model fit (all data = its training set)

    - 0.5.2-20261207
      - SVM module updates
        - The regression SVM pipelines (train_reg.sh, connectivity_ml_reg.sh) are now leakage-proof and group-aware end-to-end, mirroring the 2026-11-28 classification audit: nested CV runs rbioClass_svm_ncv_fs_v3 with group-aware outer folds (sample-ID level) in both regular and cv-only modes; the final-CV estimate (svm_m_cv) is computed by group_aware_svm_cv on raw data with the transform fit on each fold's training rows only; in cv-only mode the whole-dataset transform moved from before the nested CV (a leak into the nested-CV estimate) to right before the final-model fit, so dat_transform_param semantics (cv-only = whole-set fit, regular = training-only fit) and prediction artifacts are unchanged
        - Behavior note: regression CV estimates are now honest; for repeated-sampleID data they were previously inflated (rows of the same subject on both sides of a fold). svm_m_cv in regression mode keeps its field names but the accuracy fields now hold per-fold RMSE, with new fields model.type = "regression" and metric = "rmse"; no in-repo consumer reads them and prediction is unaffected
        - group_aware_svm_cv()/make_cv_folds() (dat_transform.R) extended with regression branches gated on is.numeric(y): balanced random folds (group-aware when sample IDs repeat) and per-fold RMSE; classification behavior is unchanged (canary gate re-run: G1 nested AUC 0.619, U1 0.898, T1/T2 PASS, matching the 2026-11-28 audit numbers)
        - RBioFS dependency: group-aware nested CV for regression requires RBioFS >= 0.8.3-20261207, where the sampleIds class-label conflict check in rbioClass_svm_ncv_fs_v3() runs for classification only (for a continuous response, repeated rows of one subject legitimately differ, and the pre-fix guard aborted every group-aware regression run); the RBioFS test suite passes 176 / 0 with the added regression test
        - Latent bugs fixed in the regression modules: undefined variable CORE in cv_reg_ml_svm.R final-model tuning (would crash on evaluation), and the silently-ignored singular n_core argument in reg_ml_svm.R / reg_ml_svm_nofs.R final-model tuning (now n_cores); the designed fs_failure error path (error_flag guard before extracting selected features) was added to reg_ml_svm.R and cv_reg_ml_svm.R, matching the classification twins

      - Other
        - The regression group-leak canary (canary_reg_group.csv, 40 subjects x 4 rows, continuous subject-level outcome + 16-bit subject fingerprint) added to data/leakage_canary/; run_canaries.sh gains RG1-RG3 entries (cv-only -l, cv-only -u, regular) driving train_reg.sh with an RMSE summary. Verified: honest group-aware final-CV RMSE 1.11-1.20 on the canary (theoretical level ~1.03) vs 0.74 mean for the old row-level path (folds down to 0.40); real-data smoke (ordinal-encoded effort response) green in both modes

    - 0.5.2-20261206
      - SVM module updates
        - A pre-existing bug fixed in the connectivity regression pipeline (connectivity_ml_reg.sh): after a full run, the final PLSR validation check looked for *_final_plsda_model.Rdata (classification-era naming) while the PLSR step saves *_final_plsr_model.Rdata, so every conn-regression run terminated with "Final PLSR model file not found" after the whole ML pipeline had completed; the check and the results display now use the PLSR naming (matching train_reg.sh)

      - Other
        - dev prompt file renamed docs/dev_rompts.md -> docs/dev_prompts.md (typo fix) and extended with the numeric-y validation and version bump prompts

    - 0.5.2-20261205
      - SVM module updates
        - The leakage canary suite is extended with U2 (group canary with -u, the D1 case): post-fix contract is exit 0 with an honest nested-CV AUC (never ~1.0) and a saved model file
        - Phase 3 verification matrix executed with all runs green: full conn canary suite (G1, T1, T2, U1, U2), 2D classification canary, and the regression pipeline pass end-to-end; RBioFS package tests pass (170 PASS / 0 FAIL). D1 is resolved end-to-end
        - Early numeric-y validation added to both regression input processors (reg_input_dat_process_2d.R, reg_input_dat_process.R): a categorical or logical response column now emits the new non_numeric_y token and fails in seconds with a clear error in train_reg.sh / connectivity_ml_reg.sh, instead of passing input validation and failing deep in the nested CV inside RBioFS (splines::ns()); numeric responses (including integer and ordinal encodings) are unaffected
        - The D1 failure (conn CV-only with in-fold univariate stopping mid nested CV) is resolved: root cause was the RBioFS pcutoff boundary bug (a strict P.Value < pcutoff comparison excluded the sole FDR survivor, triggering the designed fs_failure exit path); fixed in RBioFS 0.8.3-20261202 and mirrored in the whole-dataset univariate screens (univariate*.R: the single-contrast FDR branch now uses P.Value <= pcutoff)

      - Figure updates
        - New workflow diagram v2 (docs/project_workflow_v2.png, .svg, .dot): publication-ready cluster-organized layout reflecting the current pipeline state (-u as the primary option with -k deprecated, group-aware CV via group_aware_svm_cv, D1 status); the README now displays the v2 diagram

    - 0.5.2-20261201
      - SVM module updates
        - The connectivity (3D .mat) classification pipeline audited and verified leakage-proof and group-aware end-to-end: raw 2D data + flag-only config from input processing, data transformation fit on the training rows only (regular mode) or on each fold's training rows (cv-only mode), group-aware nested CV and group-aware final-CV estimate
        - The connectivity -k leak (whole-dataset _w_prior.csv pre-filter fed to the ML step with in-fold screening off) fixed: the ML step now always runs on the raw 2D data with in-fold univariate screening, matching the 2D classification modules
   
      - Other
        - Connectivity leakage canary suite added under data/leakage_canary/: deterministic 3D .mat canaries (subject-fingerprint group leak, transform fit, univariate -k), generator (make_canaries_conn.R) and one-command runner (run_canaries_conn.sh); the transform-fit verifier (verify_transform_fit.R) works unchanged for the .mat pipeline

    - 0.5.2-20261130
      - SVM module updates
        - The -k flag is deprecated: it is now an alias of -u (kept for backward compatibility only) and prints a WARNING at runtime. It is deprecated because, after the 2026-11-26/30 leakage audits, -k behaves exactly like -u, leaving a redundant flag
        - The regression modules (train_reg.sh, connectivity_ml_reg.sh) now treat -k identically to -u: univariate screening runs inside each nested CV fold on the raw 2D data; the old whole-dataset _w_prior.csv pre-filter (which leaked test-set labels into feature selection) is no longer fed to the ML step, matching the classification modules
        - -u is the primary univariate prior knowledge option in all modules; the -k/-u mutual-exclusion check is removed (they are the same option now)
        - A bug fixed for regression 2D input processing where non-numeric columns (e.g. group/ID columns carried in the csv) survived into _2D.csv and crashed the data transformation step (colMeans on a character column); such columns are now dropped from the feature set
        
      - Other
        - Help text updated in all modules: -k documented as deprecated, -u as the primary option

    - 0.5.2-20261129
      - SVM module updates
        - cv-only modules: nested cross-validation now runs on raw data with group-aware outer folds (sample-ID level) and the data transformation is fit on each fold's training rows only (rbioClass_svm_ncv_fs_v3), preventing info leakage
        - Final-CV estimate (svm_m_cv) now computed by a new group-aware CV helper (group_aware_svm_cv in dat_transform.R): outer folds keep sample-ID groups intact and the data transformation is fit on each fold's training rows only
        - The -k flag is now leakage-proof: univariate screening runs inside each nested CV fold on the full 2D data; the old whole-dataset _w_prior.csv pre-filter is no longer fed to the ML step (univariate_2d.R still runs for its plots and tables)
        - A bug fixed for ml_svm_nofs.R where the script crashes with repeated sample IDs and the -l flag: conflict_ids undefined
        - A bug fixed for ml_svm.R and cv_ml_svm.R where a failed CV-rRF-FS step crashes on extracting selected features instead of reporting the failure message
        
      - Other
        - Leakage canary test suite added under data/leakage_canary/: deterministic canary datasets, transform-fit verifier, and a one-command runner (run_canaries.sh)

    - 0.5.2-20261017
      - Data processing modules updates
        - Data transformation step separated for univariate analysis and ml analysis to prevent info leakage
      - Figure updates
        - Updated project_workflow figure to reflect the data transformation step separation

    - 0.5.2-20261015
      - SVM module updates
        - A bug fixed for cv_ml_svm_nofs.R where SHAP would fail due to input data objective mismatch: svm_training -> final_svm_data

    - 0.5.2-20260831 - 0.5.2-20260904
      - SVM module updates
        - A bug fixed` for svm_ml.R and cv_svm_ml.R where the scripts will fail when ROC-AUC produces an error
        - A bug fixed for svm_ml.R and cv_svm_ml.R where error iterations are not removed when ROC-AUC produces an error, which would like to incorrect calculation on mean(auc) and sd(auc)

    - 0.5.2-20260804 - 0.5.2-20260825
      - General updates
        - SVM R moduels updated with refined multi-core support with updated RBioFS and e1071mc dependencies
        - A bug fixed for warning handling where script stops executing when warning(s) generated
        
      - Data processing modules updates
        - For both classification and regression modules, The application now supports stratified sampling based on input sample id: this is for the case where the input sample id is not unique and the user wants to keep the same sample id in both training and test sets

    - 0.5.1 (June 25, 2026)
      - General updates
        - Code base complexity substantially reduced
          - Code base complexity substantially reduced for regression modules
          - Code base complexity substantially reduced for classification modules
          - Common utility processes unified into expanded utility scripts for classification modules
          - helper functions added for flag checks
          - helper function check_model_file added to the common utility script for checking the existence of model files
          - helper function merge_rdata added to the common utility script for merging two RData files into one RData file
            - this is used to merge the data processing config information into the SVM model file for data processing and inferencing
          - various logic improvements
        - Upon nofs and cv-only streamlining, old sh files filenames and their dependencies renamed with "legacy_" prefix
        - Typo fixes for comments and display texts
        - Description typo fixed to Description in 24 shell scripts
        - Trailing whitespace removed from all shell scripts
        - Small fixes

      - Data processing modules updates
        - Data processing config information now exported to the a "_data_processing_config.RData" file and then the SVM model file for data processing and inferencing
        - For classification models, the input files are now sorted according to the order of appearance in the contrast flag before processing into 2D and w_prior files
        - Warning messages added for minmax_norm and zscore_standardization: "WARNING: minmax_norm=TRUE, zscore_standardization=TRUE: equivalent to zscore_standardization=TRUE only."
          - Explanation: running min-max and zscore transformation at the same time is the same as running whichever comes second only
        - Default value for minmax_norm set to TRUE
        - Default value for zscore_standardization set to FALSE
        - A bug fixed where the minmax and zscore transformation not properly parsed
        - A bug fixed where non-variance column remove would result in data column shift

      - Modelling module updates
        - SVM model file now includes the data processing config information
        - cv-only modules combined into their respective modules with "-x" flag
        - "nofs" modules combined into their respective regular modules with "-l" flag
        - Default value for svm_cv_centre_scale from the config file set to FALSE
          - This setting will be deprecated in a future version as data transformation is now handled by the following settings: minmax_norm, zscore_standardization
        - Messaging updated for clarity for train_class.sh and connectivity_ml.sh
        - Default htmap_key_xlab set to "Processed values" for 2D modules
        - A bug fixed where program crashes with svm_cv_centre_scale set to FALSE
        - A bug fixed for connectivity_ml.sh where the generated model files cannot be checked
        - A bug fixed where random state no longer works

      - Prediction module updates
        - Prediction module flag "-l" (input model) changed to "-b" to avoid confusion with the "-l" flag for the classification and regression modules
        - Prediction modules config files revamped
        - Prediction module code base complexity substantially reduced
        - Prediction modules reads the data processing config information from the SVM model file for new data processing and inferencing

      - Classification module updates
        - cv-only modules combined into their respective modules with "-x" flag
        - "nofs" modules combined into their respective regular modules with "-l" flag

      - Other
        - Workflow diagram added: visualizes pipeline structure


    - 0.5.0 (Nov 16, 2025)
      - General updates
        - Reduced intermediate CSV file complexity
        - Default randome_state set to 1
        - Default log2_trans and uni_analysis both set to TRUE for connectivity modules
        - Contrast group check added for classification modules
        - Config file uni_analysis automatically set to TRUE when -k is set

      - Data processing modules updates
        - Z-score standardization (mean=0, SD=1) setting added into the config files: zscore_standardization
          - When FALSE, the application only scales data to 0-1 (min-max normalization)
        - Min-Max normalization (range: 0-1) is not a setting in the config files: minmax_norm
        - Data file unique class/value check added for training data processing modules
        - A bug fixed where non-variance column remove would result in data column shift

      - Modelling modules updates
        - SHAP value implementation
      
      - Update to SVM modules
        - fscount plot name fixed


    - 0.4.2 (April 4, 2025)
      - General updates
        - Application termination behaviour updated with early stop and messaging
        - Application messaging updated


    - 0.4.1 (March 2, 2025)
      - General updates
        - More detailed error messages added
        - Error handling updated with more explicit error messaging

      - Modelling modules updates
        - CV-rRF-FS-SVM step updated with fail error handling properties


    - 0.4.0 (December 26, 2024)
      - New "no FS" version of the toolbox added: modelling only

      - General updates
        - Memory management improvement started to be implemented, more to come
        - Data NA check added for the 2D modules
        - Modeling speed improvement for all SVM modules
        - Data center_scaling added to PLS modules
        - Error handling improvement for PLS modules
        - To show version number, the shorterned "-v" flag added for all modules
        - New "uni_analysis=TRUE/FALSE" option added to the config file and the toolbox so that univariate analysis can be skipped
        - log2_trans set to FALSE as the default value for all the modules
          - When "log2_trans=FALSE", the toolbox now would skip quantile normalization
        - For 2D modules, new filter is now in place to remove all the singular value columns
        - For 2D modules, the toolbox will now automatically apply 0-1 re-scale
        - For 2D modules, the toolbox now offers z-score standardization (not 0-1) re-scale option
        - A FS bar graph is now automatically generated for the modules with FS
          - Currently, the graph settings are fixed. However, users can go into the model file and re-plot the graph using R pacakge RBioFS
        - Relative path support added for all the modules

      - Updates to the classification module
        - Added single input feature compatibility 
        - Added more error handling in cv_ml_svm.R and ml_svm.R
        - Added interpolated CV ROC-AUC plot to show all outcome labels, mean ROC with +/- ranges

      - Updates to the regression module
        - Added single input feature compatibility 
        - Added more error handling in cv_reg_ml_svm.R and reg_ml_svm.R
        - A bug fixed where train_reg.sh fails to read default config values
        - A bug fixed where SFS plotting not included in the "_svm_results.txt" file
        - Typo fixes for error messages
      
      - Updates to the prediction module
        - A bug fixed where the prediction module does not work properly

      - Other updates
        - Individual R file version tracking removed
        - Various syntax updates
        - Better code organization with application version, citation and common utilities files


    - 0.3.2 (July 1, 2021)
      - Updates to modelling modules
        - AUC scores now included in .RData model files

      - Updates to prediction modules
        - connectivity_predict.sh now properly processes 3D mat matrices with only one subject to predict

      - Typo fixes


    - 0.3.1 (May.12.2021)
      - More citations added

      
    - 0.3.0 (March.28.2021)
      - General updates
        - Naive data classification module: connectivity_predict.sh predict_class.sh
        - Users now can designate config files via "-m" flag for all modules
          - config file template can be found in application folder as a reference
        - All the 2D commands renamed to "train.sh" format:
            connectivity_ml_2d.sh -> train_class.sh
            connectivity_ml_reg_2d.sh -> train_reg.sh
            cv_connectivity_ml_2d.sh -> cv_train_class.sh
            cv_connectivity_ml_reg_2d.sh -> cv_train_reg.sh
        - Non-nested CV without FS analysis added to all modules
        - Additional flag check added to all sh files
        - Fixed the "invalid ncomp" issue
        - Fixed a bug where parallel computing always uses the max number of cores
        - Other bug fixes 
      
      - Updates to classification modules
        - Additional analysis added to ml_svm.R and cv_ml_svm.R
          - Additional display options added to train, connectivity, cv_train and cv_connectivity 
            commands to accommodate the above
        - Error handling substantially updated
        - A bug fixed where the ROC-AUC won't work for some data in both CV only and regular modes


    - 0.2.1 (June.10.2020)        
      - General updates
        - Heatmap row now displays connection names for all non-2d modules
        - Log2 transformation updated into "by feature" mode for all modules
        - In the SVM models, item "svm_rf_selected_pairs" changed to "svm_rf_selected_features" 
        - Small bug fixes     


    - 0.2.0
      - New modules
        - "CV only" equivalents added for all the modules:
          - cv_connectivity_ml.sh
          - cv_connectivity_ml_2d.sh
          - cv_connectivity_ml_reg.sh
          - cv_connectivity_ml_reg_2d.sh

      - General updates
        - A separate univariate analysis now integrated to the CV process for all modules. and skipable
        - The existing univariate analysis now mandatory for all modules
        - Univariate prior knowledge flag -k added to all modules
        - Random state added to all modules
        - Error handling added to rRF-FS plotting
        - Citation added
        - CV-SVM-rRF-FS heatmap labels fixed for all modules
      
      - Updates to classification module
        - Best CV model selection functionality added for CV-SVM-rRF-FS for connectivity_ml.sh and connectivity_ml_2d.sh
        - CV-SVM-rRF-FS hierarchical heatmap re-enabled for the classification module
        - Error check added to the PLS-DA module
        - RFFS heatmap now displays the top colour strip
        - A bug fixed for ml_svm.R where y column was missing during random sampling
        - Fixed a bug for univariate modules where supervised hierarchical clustering will fail for contrasts with more than two groups

      - Updates to regression module
        - Best CV model selection functionality added for CV-SVM-rRF-FS for connectivity_ml_reg.sh and connectivity_ml_reg_2d.sh
        - Regression module now correct displays total CV RMSE on the result information page
        - PLSR analysis added to connectivity_ml_reg_2d.sh
        - Error check added to the PLSR module
        - ROC-AUC removed from regression modules
      
      - Other small bug fixes
      

    - 0.1
      - General updates
        - SVM now saves training and test data as csv files

      - Updates to connectivity_ml.sh
        - Unsorted annotation file support
        - Resampling is now stratified
        - Error handling added for supervised hierarchical clustering analysis when only one significant result found
        - Small formatting fix for univariate module
        - A bug fixed for supervised clustering analysis where the functionality processes heatmaps using all groups when more than three groups
        - A bug fixed for the display messaging order
        - A bug fixed for univariate.R where it fails to produce significant feature subset when having more than two groups
      
      - Updates to connectivity_ml_2d.sh
        - Unsorted annotation file support
        - Resampling is now stratified
        - Error handling added for supervised hierarchical clustering analysis when only one significant result found
        - Small formatting fix for univariate module
        - A bug fixed for supervised clustering analysis where the functionality processes heatmaps using all groups when more than three groups
        - A bug fixed for univariate_2D.R where it fails to produce significant feature subset when having more than two groups
      
      - Updates to the regression module          
        - PLSR functionality added so PLS VIP and permutation are done as a validation for SVM-rRF-FS process
        - Accordingly, new R file reg_plsr_val_svm.R added


    - 0.0.3
      - General updates
        - The non-2D applications now able to take node file
          - All related sh and R files updated for this update
        - SVM process now export the nested cross-validation results as part of the model files
        - Directory structure updated
        - R files put to the folder: R_files
          - All sh files updated for this change

      - New module connectivity_ml_2d.sh added
        - input_dat_process_2d.R added

      - New module connectivity_ml_reg_2d.sh added
        - reg_input_dat_process_2d.R added

      - Updates to connectivity_ml.sh (and the associated R modules)
        - Updates to connectivity_ml.sh
          - Check added for annotation file and input sample size

        - Updates to input_dat_process.R
          - Check added for annotation file and input sample size

      - Updates to connectivity_ml_reg.sh (and the associated R modules)
        - Updates to connectivity_ml_reg.sh
          - Check added for annotation file and input sample size

        - Updates to reg_input_dat_process.R
          - Check added for annotation file and input sample size

      - A bugs fixed for reg_ml_svm.R, now with correct error metric


    - 0.0.2 (May.22.2019)
      - Updates to connectivity_ml.sh (and the associated R modules)
        - Updates to univariate.R
          - Weights now incorporated for univariate analysis

      - Updates to connectivity_ml_reg.sh (and the associated R modules)
        - Updates to reg_univariate.R
          - Weights now incorporated for univariate analysis

        - Updates to reg_ml_svm.R
          - Hierarchical clustering added after SVM
          - Subsetted data with selected connections now exported as a CSV file for the subsequent deep learning steps
          - Code base optimization

      - Bug fixes


    - 0.0.1
      - Initial commit
