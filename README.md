# Neuro-ML-tools (NMT)

Neuro-ML-tools (NMT): A bash application for automating machine learning analysis for neuroimaging connectivity and vectorized 2D tabular data

![NMT Workflow](docs/project_workflow_v2.png)

Please cite the following if you are to use this application:

      Zhang J, Wong SM, Richardson DJ, Rakesh J, Dunkley BT. 2020. Predicting PTSD severity using longitudinal magnetoencephalography with a multi-step learning framework. Journal of Neuro Engineering. 17: 066013. doi: 10.1088/1741-2552/abc8d6.
      Zhang J, Richardson DJ, Dunkley BT. 2020. Classifying post-traumatic stress disorder using the magnetoencephalographic connectome and machine learning. Scientific Reports. 10(1):5937. doi: 10.1038/s41598-020-62713-5.
      Zhang J, Hadj-Moussa H, Storey KB. 2016. Current progress of high-throughput microRNA differential expression analysis and random forest gene selection for model and non-model systems: an R implementation. J Integr Bioinform. 13: 306. doi: 10.1515/jib-2016-306.

## Version History

    - 0.5.2 (December 15, 2026)
      - General updates
        - SVM R modules updated with refined multi-core support with updated RBioFS and e1071mc dependencies
        - A bug fixed for warning handling where script stops executing when warning(s) generated

      - SVM module updates
        - The leakage audits (2026-11-26 through 2026-12-09) make the full classification and regression SVM/PLS paths leakage-proof and group-aware end-to-end:
          - CV-only modules: nested cross-validation now runs on raw data with group-aware outer folds (sample-ID level) and the data transformation is fit on each fold's training rows only (rbioClass_svm_ncv_fs_v3); the final model is fit on the whole dataset (all data = its training set) with a whole-dataset transform
          - The -k flag is deprecated: it is now an alias of -u (kept for backward compatibility only; prints a WARNING at runtime). -u is the primary univariate prior knowledge option in all modules; univariate screening runs inside each nested CV fold on the raw 2D data. The old whole-dataset _w_prior.csv pre-filter (which leaked test-set labels into feature selection) is no longer fed to the ML step in any pipeline, classification or regression, 2D or connectivity
          - The regression modules (train_reg.sh, connectivity_ml_reg.sh) are leakage-proof and group-aware end-to-end, mirroring the classification audit
          - The CV-only PLS-DA/PLSR validation leak (residual R1) is fixed via RBioFS 0.8.5-20261209: the validation CV (ncomp selection and permutation test) now uses per-segment center+scale fit on each segment's training rows only; the four PLS validation scripts pass raw features to the package, while the whole-dataset transform applies to the final model fit only
          - The connectivity (3D .mat) classification pipeline audited and verified leakage-proof and group-aware end-to-end
        - Final-CV estimate (svm_m_cv) now computed by a new group-aware CV helper (group_aware_svm_cv in dat_transform.R): outer folds keep sample-ID groups intact and the data transformation is fit on each fold's training rows only; extended with regression branches (balanced random folds and per-fold RMSE)
        - The D1 failure (conn CV-only with in-fold univariate stopping mid nested CV) is resolved: root cause was the RBioFS pcutoff boundary bug (a strict P.Value < pcutoff comparison excluded the sole FDR survivor); fixed in RBioFS 0.8.3-20261202 and mirrored in the whole-dataset univariate screens (univariate*.R: the single-contrast FDR branch now uses P.Value <= pcutoff)
        - Dependency requirements: RBioFS >= 0.8.5-20261209 (group-aware regression nested CV requires >= 0.8.3-20261207; PLS-DA/PLSR validation leak fix in 0.8.5-20261209; the rbioReg_plsr_perm() verbose-branch and pre-fix RData perm compatibility fixes are in 0.8.4-20261213/20261214) and e1071mc >= 1.7-19 (fixes an empty-fold bug in group-aware regression fold assignment)
        - Early numeric-y validation added to both regression input processors (reg_input_dat_process_2d.R, reg_input_dat_process.R): a categorical or logical response column now emits the new non_numeric_y token and fails in seconds with a clear error in train_reg.sh / connectivity_ml_reg.sh, instead of failing deep in the nested CV inside RBioFS
        - The leakage canary suite added under data/leakage_canary/: deterministic canary datasets (2D classification, regression group, and connectivity 3D .mat including regression), the transform-fit verifier (verify_transform_fit.R), generators (make_canaries*.R) and one-command runners (run_canaries.sh, run_canaries_conn.sh); the Phase 3 verification matrix ran green end-to-end (G1, T1, T2, U1, U2; RG1-RG3; RG1R-RG3R)
        - ROC interpolation plots (rbioClass_svm_roc_auc_inter) for training and holdout test data retained from beta history and ported onto the audited nofs scripts (ml_svm_nofs.R, cv_ml_svm_nofs.R)
        - Behavior notes:
          - Regression CV estimates are now honest; for repeated-sampleID data they were previously inflated (rows of the same subject on both sides of a fold). svm_m_cv in regression mode keeps its field names but the accuracy fields now hold per-fold RMSE, with new fields model.type = "regression" and metric = "rmse"; no in-repo consumer reads them and prediction is unaffected
          - PLS-DA/PLSR validation RMSEP/adjCV values and therefore occasionally the selected ncomp (plsda_m_optim) change by design (honest per-segment transform); final model coefficients, score/VIP plots and AUC values are unchanged
        - A bug fixed for the connectivity regression pipeline (connectivity_ml_reg.sh): the flag-parsing getopts string in scripts/sys_init_reg_conn.sh was missing "l" and "x", so every -l (nofs) and -x (cv-only) invocation terminated with "ERROR: Invalid option" before any analysis ran
        - A pre-existing bug fixed in the connectivity regression pipeline: after a full run, the final PLSR validation check looked for the classification-era *_final_plsda_model.Rdata name while the PLSR step saves *_final_plsr_model.Rdata, so every conn-regression run terminated with "Final PLSR model file not found" after the whole ML pipeline had completed
        - A bug fixed for ml_svm_nofs.R where the script crashes with repeated sample IDs and the -l flag: conflict_ids undefined
        - A bug fixed for ml_svm.R and cv_ml_svm.R where a failed CV-rRF-FS step crashes on extracting selected features instead of reporting the failure message
        - A bug fixed for cv_ml_svm_nofs.R where SHAP would fail due to input data objective mismatch: svm_training -> final_svm_data
        - A bug fixed for svm_ml.R and cv_ml_svm.R where the scripts will fail when ROC-AUC produces an error, and error iterations are not removed when ROC-AUC produces an error, which would like to incorrect calculation on mean(auc) and sd(auc)
        - Latent bugs fixed in the regression modules: undefined variable CORE in cv_reg_ml_svm.R final-model tuning (would crash on evaluation), and the silently-ignored singular n_core argument in reg_ml_svm.R / reg_ml_svm_nofs.R final-model tuning (now n_cores); the designed fs_failure error path (error_flag guard before extracting selected features) was added to reg_ml_svm.R and cv_reg_ml_svm.R, matching the classification twins

      - Data processing modules updates
        - Data transformation step separated for univariate analysis and ml analysis to prevent info leakage
        - For both classification and regression modules, The application now supports stratified sampling based on input sample id: this is for the case where the input sample id is not unique and the user wants to keep the same sample id in both training and test sets
        - A bug fixed for regression 2D input processing where non-numeric columns (e.g. group/ID columns carried in the csv) survived into _2D.csv and crashed the data transformation step (colMeans on a character column); such columns are now dropped from the feature set

      - Figure updates
        - New workflow diagram v2 (docs/project_workflow_v2.png, .svg, .dot): publication-ready cluster-organized layout reflecting the current pipeline state (-u as the primary option with -k deprecated, group-aware CV via group_aware_svm_cv, D1 status); the README now displays the v2 diagram

      - Other
        - Help text updated in all modules: -k documented as deprecated, -u as the primary option
        - Cosmetic fix: the classification/regression PLS-validation banners (train_class.sh, train_reg.sh, connectivity_ml.sh, connectivity_ml_reg.sh) and the "Final SVM model saved to file" lines in the regression and nofs R scripts now print the actual saved model filename (correct _final_svr_model.Rdata suffix and cv_only_/nofs_ prefixes) instead of hardcoded names; display-only, no analysis behavior changed
        - Dev prompt file renamed docs/dev_rompts.md -> docs/dev_prompts.md (typo fix) and extended throughout the release cycle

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
