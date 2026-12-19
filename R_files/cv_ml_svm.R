# ------ general info --------
## name: cv_ml_svm.R
## purpose: svm modelling featuring rRF-FS

## flags from Rscript
# NOTE: the order of the flags depends on the Rscript command
args <- commandArgs()
# print(args)

######  load libraries --------
require(RBioFS)
require(RBioArray)
require(foreach)
require(parallel)
require(limma)

# ------ sys variables --------
# --- warning flags ---
CORE_OUT_OF_RANGE <- FALSE

# ------ processing varaibles ------
# --- file name variables ---
DAT_FILE <- args[6] # ML file

# --- directory variables ---
RES_OUT_DIR <- args[8]

# NOTE: convert string to expression using eval(parse(text = "string"))
# -- from flags --
PSETTING <- eval(parse(text = args[9]))
CORES <- as.numeric(args[10])
if (PSETTING && CORES > parallel::detectCores()) {
  CORE_OUT_OF_RANGE <- TRUE
  CORES <- parallel::detectCores() - 1
}

# -- (from config file) --
CPU_CLUSTER <- args[11]
TRAINING_PERCENTAGE <- as.numeric(args[12])
if (TRAINING_PERCENTAGE <= options()$ts.eps || TRAINING_PERCENTAGE == 1) TRAINING_PERCENTAGE <- 0.8

# ------ config list ------
#### note: to remove TRAINING_PERCENTAGE config for CV modules ###
CONFIG_LIST <- list(
  MAT_FILE_NO_EXT = args[7],
  TRAINING_PERCENTAGE = TRAINING_PERCENTAGE,
  SVM_CV_CENTRE_SCALE = eval(parse(text = args[13])),
  SVM_CV_KERNEL = args[14],
  SVM_CV_CROSS_K = as.numeric(args[15]),
  SVM_CV_TUNE_METHOD = args[16],
  SVM_CV_TUNE_CROSS_K = as.numeric(args[17]),
  SVM_CV_TUNE_BOOT_N = as.numeric(args[18]),
  SVM_CV_FS_RF_IFS_NTREE = as.numeric(args[19]),
  SVM_CV_FS_RF_SFS_NTREE = as.numeric(args[20]),
  SVM_CV_BEST_MODEL_METHOD = args[21],
  SVM_CV_FS_COUNT_CUTOFF = as.numeric(args[22]),
  SVM_CROSS_K = as.numeric(args[23]),
  SVM_TUNE_CROSS_K = as.numeric(args[24]),
  SVM_TUNE_BOOT_N = as.numeric(args[25]),
  SVM_PERM_METHOD = args[26],
  SVM_PERM_N = as.numeric(args[27]),
  SVM_PERM_PLOT_SYMBOL_SIZE = as.numeric(args[28]),
  SVM_PERM_PLOT_LEGEND_SIZE = as.numeric(args[29]),
  SVM_PERM_PLOT_X_LABEL_SIZE = as.numeric(args[30]),
  SVM_PERM_PLOT_X_TICK_LABEL_SIZE = as.numeric(args[31]),
  SVM_PERM_PLOT_Y_LABEL_SIZE = as.numeric(args[32]),
  SVM_PERM_PLOT_Y_TICK_LABEL_SIZE = as.numeric(args[33]),
  SVM_PERM_PLOT_WIDTH = as.numeric(args[34]),
  SVM_PERM_PLOT_HEIGHT = as.numeric(args[35]),
  SVM_ROC_SMOOTH = eval(parse(text = args[36])),
  SVM_ROC_SYMBOL_SIZE = as.numeric(args[37]),
  SVM_ROC_LEGEND_SIZE = as.numeric(args[38]),
  SVM_ROC_X_LABEL_SIZE = as.numeric(args[39]),
  SVM_ROC_X_TICK_LABEL_SIZE = as.numeric(args[40]),
  SVM_ROC_Y_LABEL_SIZE = as.numeric(args[41]),
  SVM_ROC_Y_TICK_LABEL_SIZE = as.numeric(args[42]),
  SVM_ROC_WIDTH = as.numeric(args[43]),
  SVM_ROC_HEIGHT = as.numeric(args[44]),
  PCA_SCALE_DATA = eval(parse(text = args[45])),
  PCA_CENTRE_DATA = eval(parse(text = args[46])),
  PCA_BIPLOT_SAMPLELABEL_TYPE = args[47],
  PCA_BIPLOT_SAMPLELABEL_SIZE = as.numeric(args[48]),
  PCA_BIPLOT_SYMBOL_SIZE = as.numeric(args[49]),
  PCA_BIPLOT_ELLIPSE = eval(parse(text = args[50])),
  PCA_BIPLOT_LOADING = eval(parse(text = args[51])),
  PCA_BIPLOT_LOADING_TEXTSIZE = as.numeric(args[52]),
  PCA_BIPLOT_MULTI_DENSITY = eval(parse(text = args[53])),
  PCA_BIPLOT_MULTI_STRIPLABEL_SIZE = as.numeric(args[54]),
  PCA_RIGHTSIDE_Y = eval(parse(text = args[55])),
  PCA_X_TICK_LABEL_SIZE = as.numeric(args[56]),
  PCA_Y_TICK_LABEL_SIZE = as.numeric(args[57]),
  PCA_WIDTH = as.numeric(args[58]),
  PCA_HEIGHT = as.numeric(args[59]),
  SVM_RFFS_PCA_PC = eval(parse(text = args[60])),
  SVM_RFFS_PCA_BIPLOT_ELLIPSE_CONF = as.numeric(args[61]),
  # below: for if to do the univariate reduction
  CVUNI = eval(parse(text = args[62])),
  LOG2_TRANS = eval(parse(text = args[63])),
  CONTRAST = args[64],
  UNI_FDR = eval(parse(text = args[65])),
  UNI_ALPHA = as.numeric(args[66]),
  # below: RFFS heatmap
  RFFS_HTMAP_TEXTSIZE_COL = as.numeric(args[67]),
  RFFS_HTMAP_TEXTANGLE_COL = as.numeric(args[68]),
  HTMAP_LAB_ROW = eval(parse(text = args[69])),
  RFFS_HTMAP_TEXTSIZE_ROW = as.numeric(args[70]),
  RFFS_HTMAP_KEYSIZE = as.numeric(args[71]),
  RFFS_HTMAP_KEY_XLAB = args[72],
  RFFS_HTMAP_KEY_YLAB = args[73],
  RFFS_HTMAP_MARGIN = eval(parse(text = args[74])),
  RFFS_HTMAP_WIDTH = as.numeric(args[75]),
  RFFS_HTMAP_HEIGHT = as.numeric(args[76]),
  RANDOM_STATE = as.numeric(args[77])
)

# ------ set random state if available ------
# 0 is a legal seed; NA (non-numeric input) means unseeded
if (!is.na(CONFIG_LIST$RANDOM_STATE)) {
  set.seed(CONFIG_LIST$RANDOM_STATE)
}

# ------ load leak-free data transformation helpers ------
# cwd is the repo root before setwd below, so the relative path resolves
source("R_files/dat_transform.R")

# absolutize before setwd: cwd changes below, so all repo-relative or
# OUT_DIR-relative args must be resolved while cwd is still the repo root
RES_OUT_DIR <- normalizePath(RES_OUT_DIR, mustWork = FALSE)
DAT_FILE <- normalizePath(DAT_FILE, mustWork = FALSE)

# ------ set the output directory as the working directory ------
# setwd(RES_OUT_DIR) # the folder that all the results will be exports to
setwd(RES_OUT_DIR) # the folder that all the results will be exports to

# ------ load and processed ML data files ------
ml_dfm <- read.csv(file = DAT_FILE, stringsAsFactors = FALSE, check.names = FALSE)
ml_dfm$y <- factor(ml_dfm$y, levels = unique(ml_dfm$y))
input_n_total_features <- ncol(ml_dfm[, !names(ml_dfm) %in% c("sampleid", "y"), drop = FALSE])

# detect non-unique sample IDs (mirrors ml_svm.R; drives the group-aware final
# fit sampleIds and the D8 n_cores force)
has_repeated_sampleid <- length(unique(ml_dfm$sampleid)) < nrow(ml_dfm)

# ------ data transformation (CV-only mode) ------
# The nested CV below receives the RAW data: rbioClass_svm_ncv_fs_v3 keeps
# sampleid groups intact across the outer folds and fits the minmax/zscore
# transform on each outer fold's training rows only (per-fold, leak-free).
# The final model is fit on the whole dataset (all data = its training set), so
# a whole-dataset transform is applied right before model fitting; the fitted
# parameters are stored in dat_transform_param and applied to new data at
# prediction time.
tr <- load_dat_process_config(RES_OUT_DIR, CONFIG_LIST$MAT_FILE_NO_EXT)
ml_dfm_raw <- ml_dfm # raw copy kept for the group-aware final CV estimate

# ------ internal nested cross-validation and feature selection ------
error_flag <- NA
sink(file = paste0(CONFIG_LIST$MAT_FILE_NO_EXT, "_svm_results.txt"), append = TRUE)
cat("------ Internal nested cross-validation with rRF-FS ------\n")
if (input_n_total_features == 1) {
  cat("WARNING: input data for ML only has one feature. No need for nested CV-rRF-FS-SVM analysis")
  svm_rf_selected_features <- names(ml_dfm[, !names(ml_dfm) %in% c("sampleid", "y"), drop = FALSE])
  rffs_selected_dfm <- ml_dfm
  # initialize objects that the multi-feature path creates later, so the final
  # save() below does not fail on missing objects (R-H2 fix, Phase 1 batch 1d;
  # mirrors ml_svm.R)
  svm_nested_cv_fs <- NULL
  rffs_nested_cv_auc <- NA
  final_cv_auc <- NA
  svm_m_training_svm_roc_auc <- NA
} else {
  tryCatch(
    {
      nested_cv_x <- ml_dfm[, !colnames(ml_dfm) %in% c("sampleid", "y")]
      nested_cv_y <- factor(ml_dfm$y, levels = unique(ml_dfm$y))
      # rbioClass_svm_ncv_fs_v3 (not the base variant): group-aware outer folds
      # (sampleIds) + per-fold transform (center.scale = TRUE triggers a
      # minmax/zscore fit on each fold's training rows only)
      svm_nested_cv_fs <- rbioClass_svm_ncv_fs_v3(
        x = nested_cv_x,
        y = nested_cv_y,
        sampleIds = ml_dfm$sampleid,
        univariate.fs = CONFIG_LIST$CVUNI, uni.log2trans = CONFIG_LIST$LOG2_TRANS,
        uni.fdr = CONFIG_LIST$UNI_FDR, uni.alpha = CONFIG_LIST$UNI_ALPHA,
        uni.contrast = CONFIG_LIST$CONTRAST,
        center.scale = isTRUE(tr$minmax) || isTRUE(tr$zscore),
        zscore = isTRUE(tr$zscore), minmax = isTRUE(tr$minmax),
        kernel = CONFIG_LIST$SVM_CV_KERNEL,
        cross.k = CONFIG_LIST$SVM_CV_CROSS_K,
        tune.method = CONFIG_LIST$SVM_CV_TUNE_METHOD,
        tune.cross.k = CONFIG_LIST$SVM_CV_TUNE_CROSS_K,
        tune.boot.n = CONFIG_LIST$SVM_CV_TUNE_BOOT_N,
        fs.method = "rf",
        rf.ifs.ntree = CONFIG_LIST$SVM_CV_FS_RF_IFS_NTREE, rf.sfs.ntree = CONFIG_LIST$SVM_CV_FS_RF_SFS_NTREE,
        fs.count.cutoff = CONFIG_LIST$SVM_CV_FS_COUNT_CUTOFF,
        cross.best.model.method = CONFIG_LIST$SVM_CV_BEST_MODEL_METHOD,
        parallelComputing = PSETTING, n_cores = CORES,
        clusterType = CPU_CLUSTER,
        verbose = TRUE
      )
    },
    error = function(e) {
      cat(paste0("\nCV-rRF-FS-SVM feature selection step failed. try a larger uni_alpha value or running the command without -u or -k\n", "\tRef error message: ", e, "\n"))
      error_flag <<- "fs_failure\n" # use <<- to assign global vars (outside of the function)
      # assign("error_flag", "fs_failure\n", envir = .GlobalEnv)
    }
  )
  # output to the shell script BEFORE extracting from svm_nested_cv_fs, which
  # does not exist when the step failed (has to add \n so cat does not output
  # partial end of line sign: %). The sentinel must reach stdout, so close the
  # results sink before cat'ing it (S-M9 fix: previously the sentinel was cat'ed
  # inside the sink and never reached the shell).
  if (!is.na(error_flag)) {
    sink()
    cat(error_flag)
    quit()
  }

  # extract selected features
  svm_rf_selected_features <- svm_nested_cv_fs$selected.features
  rffs_selected_dfm <- ml_dfm[, colnames(ml_dfm) %in% c("sampleid", "y", svm_rf_selected_features)] # training + testing
}
sink()

sink(file = paste0(CONFIG_LIST$MAT_FILE_NO_EXT, "_svm_results.txt"), append = TRUE)
if (input_n_total_features > 1) {
  # plotting for rRF-FS
  cat("\n\n------ SFS plot error messages ------\n")
  for (i in 1:CONFIG_LIST$SVM_CV_CROSS_K) { # plot SFS curve
    tryCatch(
      {
        rbioFS_rf_SFS_plot(
          object = get(paste0("svm_nested_iter_", i, "_SFS")),
          n = "all",
          plot.file.title = paste0("svm_nested_iter_", i),
          plot.title = NULL,
          plot.titleSize = 10, plot.symbolSize = 2, plot.errorbar = c("sem"),
          plot.errorbarWidth = 0.2, plot.fontType = "sans",
          plot.xLabel = "Features",
          plot.xLabelSize = CONFIG_LIST$SVM_ROC_X_LABEL_SIZE,
          plot.xTickLblSize = CONFIG_LIST$SVM_ROC_X_TICK_LABEL_SIZE,
          plot.xAngle = 0,
          plot.xhAlign = 0.5, plot.xvAlign = 0.5,
          plot.xTickItalic = FALSE, plot.xTickBold = FALSE,
          plot.yLabel = "OOB error rate",
          plot.yLabelSize = CONFIG_LIST$SVM_ROC_Y_LABEL_SIZE, plot.yTickLblSize = CONFIG_LIST$SVM_ROC_Y_TICK_LABEL_SIZE,
          plot.yTickItalic = FALSE, plot.yTickBold = FALSE,
          plot.rightsideY = TRUE,
          plot.Width = CONFIG_LIST$SVM_ROC_WIDTH,
          plot.Height = CONFIG_LIST$SVM_ROC_HEIGHT, verbose = FALSE
        )
        cat("CV fold: ", i, ": no SFS plot error\n")
      },
      error = function(e) {
        # below: has to add \n so cat does not output partial end of line sign: %
        cat(paste0("rRF-FS iteration: ", i, " failed. No SFS plot for this iteration.\n", "\tRef error message: ", e, "\n"))
        # warning(e)
      }
    )
  }
}
sink()


# ------ whole-dataset transform for the final model (CV-only mode) ------
# In CV-only mode the whole dataset is the training set of the final model, so
# fitting the transform on all data here is not a leak for the final artifact
# (the reported nested-CV numbers above used per-fold transforms instead).
# pre-initialize so the unconditional save() below never fails on it when both
# transform flags are FALSE (R-H3 fix, Phase 1 batch 1d; the cv_ml_svm_nofs.R
# half is deferred to Phase 2 batch 2d per the fix plan §3.1)
dat_transform_param <- NULL
if (isTRUE(tr$minmax) || isTRUE(tr$zscore)) {
  feat_all <- setdiff(names(ml_dfm), c("sampleid", "y"))
  res_g <- fit_dat_transform(ml_dfm[, feat_all, drop = FALSE], minmax = tr$minmax, zscore = tr$zscore)
  ml_dfm[, feat_all] <- res_g$transformed
  dat_transform_param <- res_g$param
}

# ------ SVM modelling ------
# -- sub set the training/test data using the selected features --
if (input_n_total_features == 1) {
  final_svm_data <- ml_dfm[, !names(ml_dfm) %in% "sampleid"]
} else {
  final_svm_data <- ml_dfm[, c("y", svm_rf_selected_features)]
}

# -- modelling --
# sampleIds (M-F1): group-aware inner tuning CV and internal-CV accuracy; the
# final model fits on the whole dataset, so all of ml_dfm$sampleid is its
# training set (row-aligned with final_svm_data). n_cores (D8): e1071mc ignores
# sampleIds when n_cores <= 1, so force >= 2 cores only when repeated sampleids
# exist; the unique-id path stays byte-identical.
svm_m <- rbioClass_svm(
  x = final_svm_data[, -1, drop = FALSE], y = factor(final_svm_data$y, levels = unique(final_svm_data$y)),
  sampleIds = ml_dfm$sampleid,
  center.scale = CONFIG_LIST$SVM_CV_CENTRE_SCALE, kernel = CONFIG_LIST$SVM_CV_KERNEL,
  svm.cross.k = CONFIG_LIST$SVM_CROSS_K,
  tune.method = CONFIG_LIST$SVM_CV_TUNE_METHOD,
  tune.cross.k = CONFIG_LIST$SVM_TUNE_CROSS_K, tune.boot.n = CONFIG_LIST$SVM_TUNE_BOOT_N,
  n_cores = if (has_repeated_sampleid) max(as.integer(CORES), 2L) else CORES,
  verbose = FALSE
)

# -- CV modelling --
# Leak-free, group-aware CV estimate (see group_aware_svm_cv): outer folds keep
# sampleid groups intact and the transform is fit on each fold's training rows
# only, using the RAW data (ml_dfm has been transformed in place above).
sink(file = paste0(CONFIG_LIST$MAT_FILE_NO_EXT, "_svm_results.txt"), append = TRUE)
cat("\n\n------ CV modelling ------\n")
feat_sel_cv <- setdiff(svm_rf_selected_features, c("y", "sampleid"))
svm_m_cv <- group_aware_svm_cv(
  dfm = ml_dfm_raw[, c("y", "sampleid", feat_sel_cv), drop = FALSE],
  k = CONFIG_LIST$SVM_CROSS_K, minmax = tr$minmax, zscore = tr$zscore,
  kernel = CONFIG_LIST$SVM_CV_KERNEL,
  tune.method = CONFIG_LIST$SVM_CV_TUNE_METHOD, tune.cross.k = CONFIG_LIST$SVM_TUNE_CROSS_K,
  tune.boot.n = CONFIG_LIST$SVM_TUNE_BOOT_N,
  parallelComputing = PSETTING, n_cores = CORES,
  clusterType = CPU_CLUSTER,
  verbose = TRUE
)
sink()


# ------ permutation test and plotting ------
if (input_n_total_features == 1 && CONFIG_LIST$SVM_PERM_METHOD == "by_feature_per_y") {
  cat("WARNING: SVM_PERM_METHOD == 'by_feature_per_y' not valid with only one selected features. Set to 'by_y'.\n")
  CONFIG_LIST$SVM_PERM_METHOD <- "by_y"
}

# B-N5 (D4) / D3 legacy-only caveat: RBioFS < 0.8.4.20261218 built row-level
# permutation refits when repeated sampleids existed, so the p-value was not
# group-aware. Since 0.8.4.20261218 the permutation null is group-aware (ids
# resolve from the model's persisted $sampleIds) and the package emits its own
# boot-tuning and unique-IDs < svm.cross.k warnings, so these results-file
# warnings fire only on legacy installs (RBioFS package follow-ups 1-2,
# docs/sessions/session-20261217-phase2_execution_summary.md).
if (has_repeated_sampleid && utils::packageVersion("RBioFS") < "0.8.4.20261218") {
  sink(paste0(CONFIG_LIST$MAT_FILE_NO_EXT, "_svm_results.txt"), append = TRUE)
  cat("WARNING: repeated sampleids detected; rbioClass_svm_perm refits are row-level (RBioFS limitation), the permutation p-value is not group-aware.\n")
  if (tolower(CONFIG_LIST$SVM_CV_TUNE_METHOD) != "cross") {
    cat("WARNING: repeated sampleids detected with tune.method != 'cross'; bootstrap tuning cannot be group-aware, so the tuned internal accuracy may be optimistic.\n")
  }
  sink()
}

rbioClass_svm_perm(
  object = svm_m, perm.method = CONFIG_LIST$SVM_PERM_METHOD, nperm = CONFIG_LIST$SVM_PERM_N,
  parallelComputing = PSETTING, clusterType = CPU_CLUSTER, n_cores = CORES,
  perm.plot = FALSE,
  verbose = FALSE
)

rbioUtil_perm_plot(
  perm_res = svm_m_perm,
  plot.SymbolSize = CONFIG_LIST$SVM_PERM_PLOT_SYMBOL_SIZE,
  plot.legendSize = CONFIG_LIST$SVM_PERM_PLOT_LEGEND_SIZE,
  plot.xLabelSize = CONFIG_LIST$SVM_PERM_PLOT_X_LABEL_SIZE,
  plot.xTickLblSize = CONFIG_LIST$SVM_PERM_PLOT_X_TICK_LABEL_SIZE,
  plot.yLabelSize = CONFIG_LIST$SVM_PERM_PLOT_Y_LABEL_SIZE,
  plot.yTickLblSize = CONFIG_LIST$SVM_PERM_PLOT_Y_TICK_LABEL_SIZE,
  plot.Width = CONFIG_LIST$SVM_PERM_PLOT_WIDTH, plot.Height = CONFIG_LIST$SVM_PERM_PLOT_HEIGHT,
  verbose = FALSE
)

sink(file = paste0(CONFIG_LIST$MAT_FILE_NO_EXT, "_svm_results.txt"), append = TRUE)
cat("\n\n------ Permutation test results display ------\n")
svm_m_perm
sink()


# ------ ROC-AUC ------
sink(file = paste0(CONFIG_LIST$MAT_FILE_NO_EXT, "_svm_results.txt"), append = TRUE)
cat("\n\n------ ROC-AUC results display ------\n")
if (input_n_total_features == 1) {
  cat("WARNING: no need for ROC for CV-rRF-FS-SVM models with only one input feature.\n")
} else {
  cat("-- On CV-SVM-rRF-FS (nested) models --\n")
  # R-M4/M-F8: pre-initialize the save()-list objects so a failed ROC block
  # cannot leave them undefined before save() (the single-feature branch above
  # already does this); overwritten on the success paths
  rffs_nested_cv_auc <- NA
  final_cv_auc <- NA
  svm_m_training_svm_roc_auc <- NA
  tryCatch(
    # nested cv roc-auc
    rbioClass_svm_cv_roc_auc(svm_nested_cv_fs,
      plot.smooth = CONFIG_LIST$SVM_ROC_SMOOTH,
      plot.legendSize = CONFIG_LIST$SVM_ROC_LEGEND_SIZE,
      plot.xLabelSize = CONFIG_LIST$SVM_ROC_X_LABEL_SIZE, plot.xTickLblSize = CONFIG_LIST$SVM_ROC_X_TICK_LABEL_SIZE,
      plot.yLabelSize = CONFIG_LIST$SVM_ROC_Y_LABEL_SIZE, plot.yTickLblSize = CONFIG_LIST$SVM_ROC_Y_TICK_LABEL_SIZE,
      plot.Width = CONFIG_LIST$SVM_ROC_WIDTH, plot.Height = CONFIG_LIST$SVM_ROC_HEIGHT,
      verbose = FALSE
    ),
    error = function(e) cat(paste0("nested cv roc_auc construction failure\n", "\tRef error message: ", e, "\n"))
  )


  tryCatch(
    {
      rffs_nested_cv_auc <- vector(mode = "list", length = length(unique(ml_dfm$y)))
      # M-F3: name-based extraction — key on class NAMES, not positions (a
      # fold whose roc object was built over reduced levels would scramble
      # otherwise); class missing in a fold -> NA (na.rm summary stats cover it)
      class_universe <- levels(ml_dfm$y)
      for (i in 1:length(rffs_nested_cv_auc)) {
        cls <- class_universe[i]
        out <- vector(length = length(svm_nested_cv_fs_svm_nestedcv_roc_auc))
        for (j in 1:length(svm_nested_cv_fs_svm_nestedcv_roc_auc)) {
          fold_roc <- svm_nested_cv_fs_svm_nestedcv_roc_auc[[j]]$svm.roc_object
          fold_names <- names(fold_roc) # per fold, may be reduced
          out[j] <- if (cls %in% fold_names) fold_roc[[cls]]$auc else NA_real_
        }
        rffs_nested_cv_auc[[i]] <- out
      }

      for (i in 1:length(svm_nested_cv_fs_svm_nestedcv_roc_auc)) { # set up group names for display
        skip_to_next <- FALSE
        nested_cv_names <- tryCatch(
          {
            names(svm_nested_cv_fs_svm_nestedcv_roc_auc[[i]]$svm.roc_object)
          },
          error = function(e) skip_to_next <<- TRUE
        )
        if (skip_to_next) {
          next
        } else {
          break
        }
      }
      names(rffs_nested_cv_auc) <- nested_cv_names
      if (!identical(nested_cv_names, class_universe)) {
        cat(paste0("NOTE: CV fold ROC class names (", paste(nested_cv_names, collapse = ","), ") differ from the full-data class universe (", paste(class_universe, collapse = ","), "); per-class AUCs were extracted by name (a fold missing a class yields NA).\n"))
      }
      for (i in 1:length(rffs_nested_cv_auc)) {
        cat(paste0("CV-SVM-rRF-FS ", names(rffs_nested_cv_auc)[i], " AUC(mean): ", mean(rffs_nested_cv_auc[[i]], na.rm = TRUE), "\n"))
        cat(paste0("CV-SVM-rRF-FS ", names(rffs_nested_cv_auc)[i], " AUC(SD): ", sd(rffs_nested_cv_auc[[i]], na.rm = TRUE), "\n"))
      }

      # nested cv mean roc-auc
      rbioClass_svm_cv_roc_auc_mean(
        object = svm_nested_cv_fs, roc.smooth = CONFIG_LIST$SVM_ROC_SMOOTH,
        plot.legendSize = CONFIG_LIST$SVM_ROC_LEGEND_SIZE,
        plot.xLabelSize = CONFIG_LIST$SVM_ROC_X_LABEL_SIZE, plot.xTickLblSize = CONFIG_LIST$SVM_ROC_X_TICK_LABEL_SIZE,
        plot.yLabelSize = CONFIG_LIST$SVM_ROC_Y_LABEL_SIZE, plot.yTickLblSize = CONFIG_LIST$SVM_ROC_Y_TICK_LABEL_SIZE,
        plot.Width = CONFIG_LIST$SVM_ROC_WIDTH, plot.Height = CONFIG_LIST$SVM_ROC_HEIGHT,
        verbose = FALSE
      )
      cat("\n")
    },
    error = function(e) {
      cat(paste0("ROC-AUC for nested CV-SVM-rRF-FS generated error(s) \n", "\tRef error message: ", e, "\n"))
    }
  )

  tryCatch(
    {
      cat("-- On final CV models --\n")
      # cv on mean roc-auc
      rbioClass_svm_cv_roc_auc(svm_m_cv,
        plot.smooth = CONFIG_LIST$SVM_ROC_SMOOTH,
        plot.legendSize = CONFIG_LIST$SVM_ROC_LEGEND_SIZE,
        plot.xLabelSize = CONFIG_LIST$SVM_ROC_X_LABEL_SIZE, plot.xTickLblSize = CONFIG_LIST$SVM_ROC_X_TICK_LABEL_SIZE,
        plot.yLabelSize = CONFIG_LIST$SVM_ROC_Y_LABEL_SIZE, plot.yTickLblSize = CONFIG_LIST$SVM_ROC_Y_TICK_LABEL_SIZE,
        plot.Width = CONFIG_LIST$SVM_ROC_WIDTH, plot.Height = CONFIG_LIST$SVM_ROC_HEIGHT,
        verbose = FALSE
      )

      # -- mean cv auc with interporlation --
      rbioClass_svm_cv_roc_auc_mean(
        object = svm_m_cv, roc.smooth = CONFIG_LIST$SVM_ROC_SMOOTH,
        plot.legendSize = CONFIG_LIST$SVM_ROC_LEGEND_SIZE,
        plot.xLabelSize = CONFIG_LIST$SVM_ROC_X_LABEL_SIZE, plot.xTickLblSize = CONFIG_LIST$SVM_ROC_X_TICK_LABEL_SIZE,
        plot.yLabelSize = CONFIG_LIST$SVM_ROC_Y_LABEL_SIZE, plot.yTickLblSize = CONFIG_LIST$SVM_ROC_Y_TICK_LABEL_SIZE,
        plot.Width = CONFIG_LIST$SVM_ROC_WIDTH, plot.Height = CONFIG_LIST$SVM_ROC_HEIGHT,
        verbose = FALSE
      )

      # final cv auc
      final_cv_auc <- vector(mode = "list", length = length(unique(ml_dfm$y)))
      class_universe <- levels(ml_dfm$y) # M-F3: name-based extraction (see nested block above)
      for (i in 1:length(final_cv_auc)) {
        cls <- class_universe[i]
        out <- vector(length = length(svm_m_cv_svm_cv_roc_auc))
        for (j in 1:length(svm_m_cv_svm_cv_roc_auc)) {
          tryCatch(
            {
              fold_roc <- svm_m_cv_svm_cv_roc_auc[[j]]$svm.roc_object
              fold_names <- names(fold_roc) # per fold, may be reduced
              out[j] <- if (cls %in% fold_names) fold_roc[[cls]]$auc else NA_real_
            },
            error = function(e) {
              cat(paste0("ERROR: svm_m_cv_svm_cv_roc_auc[[", j, "]] not found. Skip to next.\n", "\tRef error message: ", e, "\n"))
              out[j] <<- NA
            }
          )
        }
        final_cv_auc[[i]] <- out
      }

      for (i in 1:length(svm_m_cv_svm_cv_roc_auc)) { # set up group names for display
        skip_to_next <- FALSE
        final_cv_names <- tryCatch(
          {
            names(svm_m_cv_svm_cv_roc_auc[[i]]$svm.roc_object)
          },
          error = function(e) skip_to_next <<- TRUE
        )
        if (skip_to_next) {
          next
          cat(paste0("WARNING: svm_m_cv_svm_cv_roc_auc[[", i, "]]\n"))
        } else {
          break
        }
      }
      names(final_cv_auc) <- final_cv_names
      if (!identical(final_cv_names, class_universe)) {
        cat(paste0("NOTE: CV fold ROC class names (", paste(final_cv_names, collapse = ","), ") differ from the full-data class universe (", paste(class_universe, collapse = ","), "); per-class AUCs were extracted by name (a fold missing a class yields NA).\n"))
      }

      for (i in 1:length(final_cv_auc)) {
        if (any(is.na(final_cv_auc[[i]]))) {
          cat(paste0("\nWARNING: final_cv_auc[[", i, "]] is missing ", length(final_cv_auc[[i]][is.na(final_cv_auc[[i]])]), "|", length(final_cv_auc), " iterations. Proceed with removing them.\n"))
          }        
        cat(paste0("Final CV ", names(final_cv_auc)[i], " AUC(mean): ", mean(final_cv_auc[[i]], na.rm = TRUE), "\n"))
        cat(paste0("Final CV ", names(final_cv_auc)[i], " AUC(SD): ", sd(final_cv_auc[[i]], na.rm = TRUE), "\n"))
      }
      cat("\n-- On training data --\n")
      rbioClass_svm_roc_auc(
        object = svm_m, fileprefix = "svm_m_training",
        center.scale.newdata = CONFIG_LIST$SVM_CV_CENTRE_SCALE,
        plot.smooth = CONFIG_LIST$SVM_ROC_SMOOTH,
        plot.legendSize = CONFIG_LIST$SVM_ROC_LEGEND_SIZE, plot.SymbolSize = CONFIG_LIST$SVM_ROC_SYMBOL_SIZE,
        plot.xLabelSize = CONFIG_LIST$SVM_ROC_X_LABEL_SIZE, plot.xTickLblSize = CONFIG_LIST$SVM_ROC_X_TICK_LABEL_SIZE,
        plot.yLabelSize = CONFIG_LIST$SVM_ROC_Y_LABEL_SIZE, plot.yTickLblSize = CONFIG_LIST$SVM_ROC_Y_TICK_LABEL_SIZE,
        plot.Width = CONFIG_LIST$SVM_ROC_WIDTH, plot.Height = CONFIG_LIST$SVM_ROC_HEIGHT,
        verbose = FALSE
      )
    },
    error = function(e) {
      cat(paste0("ROC-AUC for final cv and final models generated error(s)\n", "\tRef error message: ", e, "\n"))
      rffs_nested_cv_auc <- NA
    }
  )
}
sink()


# ------ SHAP analysis ------
sink(file = paste0(CONFIG_LIST$MAT_FILE_NO_EXT, "_svm_results.txt"), append = TRUE)
cat("\n\n------ Aggregated SHAP analysis messages ------\n")
warn_msg <- NULL
shap_out <- tryCatch(
  withCallingHandlers(
    rbioClass_svm_shap_aggregated(
      model = svm_m, X = final_svm_data[, -1], bg_X = final_svm_data[, -1],
      parallelComputing = PSETTING, clusterType = "PSOCK",
      n_cores = CORES,
      randomState = CONFIG_LIST$RANDOM_STATE,
      plot.type = "both", plot.n = Inf,
      plot.filename.prefix = "svm_m",
      plot.bee.colorscale = "D",
      plot.xLabel = NULL, plot.yLabel = NULL, plot.yTickLblSize = 12,
      plot.Width = 410, plot.Height = 255
    ),
    warning = function(w) {
      warn_msg <<- w$message
      invokeRestart("muffleWarning")
    }
  ),
  error = function(e) {
    cat(paste0("\nError(s) generated during aggregated SHAP analysis\n", "\tError message: ", e, "\n"))
    NULL # Returns NULL if a hard error breaks the code
  }
)
if (!is.null(warn_msg)) cat(paste0("\nWarning message(s) generated during aggregated SHAP analysis\n", "\tRef warning message: ", warn_msg, "\n"))
sink()


# ------ PCA & clustering ------
# -- PCA --
# below: FS PCA on all data
sink(file = paste0(CONFIG_LIST$MAT_FILE_NO_EXT, "_svm_results.txt"), append = TRUE)
cat("\n\n------ PCA error messages ------\n")
if (length(CONFIG_LIST$SVM_RFFS_PCA_PC) > length(svm_rf_selected_features)) {
  CONFIG_LIST$SVM_RFFS_PCA_PC <- 1:length(svm_rf_selected_features)
  cat("PCA: set PCs greater than selected features. Proceed with PC = number of features\n")
}

pca_svm_rffs_all_samples <- data.frame(
  row_num = 1:nrow(rffs_selected_dfm), rffs_selected_dfm[, !colnames(rffs_selected_dfm) %in% "sampleid"],
  check.names = FALSE
)

tryCatch(
  {
    rbioFS_PCA(
      input = pca_svm_rffs_all_samples, sampleIDVar = "row_num", groupIDVar = "y",
      scaleData = CONFIG_LIST$PCA_SCALE_DATA, centerData = CONFIG_LIST$PCA_CENTRE_DATA, boxplot = TRUE,
      boxplot.Title = NULL, boxplot.Width = CONFIG_LIST$PCA_WIDTH, boxplot.Height = CONFIG_LIST$PCA_HEIGHT,
      biplot = TRUE, biplot.comps = CONFIG_LIST$SVM_RFFS_PCA_PC, biplot.Title = NULL,
      biplot.sampleLabel.type = CONFIG_LIST$PCA_BIPLOT_SAMPLELABEL_TYPE, biplot.sampleLabelSize = CONFIG_LIST$PCA_BIPLOT_SAMPLELABEL_SIZE,
      biplot.sampleLabel.padding = 0.5, biplot.SymbolSize = CONFIG_LIST$PCA_BIPLOT_SYMBOL_SIZE,
      biplot.ellipse = CONFIG_LIST$PCA_BIPLOT_ELLIPSE, biplot.ellipse_conf = CONFIG_LIST$SVM_RFFS_PCA_BIPLOT_ELLIPSE_CONF,
      biplot.xAngle = 0, biplot.xhAlign = 0.5, biplot.xvAlign = 0.5,
      biplot.loadingplot = CONFIG_LIST$PCA_BIPLOT_LOADING, biplot.loadingplot.textsize = CONFIG_LIST$PCA_BIPLOT_LOADING_TEXTSIZE,
      biplot.mtx.densityplot = CONFIG_LIST$PCA_BIPLOT_MULTI_DENSITY, biplot.mtx.stripLblSize = CONFIG_LIST$PCA_BIPLOT_MULTI_STRIPLABEL_SIZE,
      biplot.Width = CONFIG_LIST$PCA_WIDTH, biplot.Height = CONFIG_LIST$PCA_HEIGHT, rightsideY = CONFIG_LIST$PCA_RIGHTSIDE_Y,
      fontType = "sans", xTickLblSize = CONFIG_LIST$PCA_X_TICK_LABEL_SIZE, yTickLblSize = CONFIG_LIST$PCA_Y_TICK_LABEL_SIZE,
      verbose = FALSE
    )
    cat("No PCA error\n")
  },
  error = function(e) {
    cat(paste0("ERROR: PCA failed. Check the data. \n", "\tError message: ", e, "\n"))
    # warning((e))
  }
)
sink()

sink(file = paste0(CONFIG_LIST$MAT_FILE_NO_EXT, "_svm_results.txt"), append = TRUE)
cat("\n\n------ hcluster error messages ------\n")
# -- hcluster after nested CV: all data --
rffs_selected_E <- rffs_selected_dfm[, -c(1:2)] # all sample: training + test
normdata_crosscv <- list(
  E = t(rffs_selected_E),
  genes = data.frame(ProbeName = seq(ncol(rffs_selected_E)), pair = colnames(rffs_selected_E)),
  targets = data.frame(id = seq(nrow(rffs_selected_dfm)), sample = rffs_selected_dfm$sampleid),
  ArrayWeight = NULL
)
tryCatch(
  {
    if (CONFIG_LIST$HTMAP_LAB_ROW) {
      rbioarray_hcluster(
        plotName = paste0(CONFIG_LIST$MAT_FILE_NO_EXT, "_hclust_nestedcv_all_samples"),
        fltlist = normdata_crosscv, n = "all",
        fct = factor(rffs_selected_dfm$y, levels = unique(rffs_selected_dfm$y)),
        ColSideCol = TRUE,
        sampleName = normdata_crosscv$targets$sample,
        genesymbolOnly = FALSE,
        trace = "none", ctrlProbe = FALSE, rmControl = FALSE,
        srtCol = CONFIG_LIST$RFFS_HTMAP_TEXTANGLE_COL, offsetCol = 0,
        key.title = "", dataProbeVar = "pair",
        cexCol = CONFIG_LIST$RFFS_HTMAP_TEXTSIZE_COL, cexRow = CONFIG_LIST$RFFS_HTMAP_TEXTSIZE_ROW,
        keysize = CONFIG_LIST$RFFS_HTMAP_KEYSIZE,
        key.xlab = CONFIG_LIST$RFFS_HTMAP_KEY_XLAB,
        key.ylab = CONFIG_LIST$RFFS_HTMAP_KEY_YLAB,
        plotWidth = CONFIG_LIST$RFFS_HTMAP_WIDTH, plotHeight = CONFIG_LIST$RFFS_HTMAP_HEIGHT,
        margin = CONFIG_LIST$RFFS_HTMAP_MARGIN
      )
    } else {
      rbioarray_hcluster(
        plotName = paste0(CONFIG_LIST$MAT_FILE_NO_EXT, "_hclust_nestedcv_all_samples"),
        fltlist = normdata_crosscv, n = "all",
        fct = factor(rffs_selected_dfm$y, levels = unique(rffs_selected_dfm$y)),
        ColSideCol = TRUE,
        sampleName = normdata_crosscv$targets$sample,
        genesymbolOnly = FALSE,
        trace = "none", ctrlProbe = FALSE, rmControl = FALSE,
        srtCol = CONFIG_LIST$RFFS_HTMAP_TEXTANGLE_COL, offsetCol = 0,
        key.title = "", dataProbeVar = "pair", labRow = FALSE,
        cexCol = CONFIG_LIST$RFFS_HTMAP_TEXTSIZE_COL, cexRow = CONFIG_LIST$RFFS_HTMAP_TEXTSIZE_ROW,
        keysize = CONFIG_LIST$RFFS_HTMAP_KEYSIZE,
        key.xlab = CONFIG_LIST$RFFS_HTMAP_KEY_XLAB,
        key.ylab = CONFIG_LIST$RFFS_HTMAP_KEY_YLAB,
        plotWidth = CONFIG_LIST$RFFS_HTMAP_WIDTH, plotHeight = CONFIG_LIST$RFFS_HTMAP_HEIGHT,
        margin = CONFIG_LIST$RFFS_HTMAP_MARGIN
      )
    }
    cat("No hclust error\n")
  },
  error = function(e) {
    cat(paste0("ERROR: hclustering failed..skipped.\n", "\tRef error message: ", e, "\n"))
  },
  warning = function(w) {
    cat(paste0("WARNING: hclustering failed..skipped.\n", "\tRef warning message: ", w, "\n"))
  }
)
sink()


# ------ clean up the mess and export ------
## variables for display
orignal_y <- factor(ml_dfm$y, levels = unique(ml_dfm$y))
orignal_y_summary <- foreach(i = 1:length(levels(orignal_y)), .combine = "c") %do%
  paste0(levels(orignal_y)[i], "(", summary(orignal_y)[i], ")")

## FS count plot
# guard: single-feature mode sets svm_nested_cv_fs to NULL and rbioUtil_fscount_plot
# hard-stops on NULL (M-F7/R-H6 fix, Phase 1 batch 1d)
if (!is.null(svm_nested_cv_fs)) {
  rbioUtil_fscount_plot(svm_nested_cv_fs,
    export.name = paste0("cv_only_", CONFIG_LIST$MAT_FILE_NO_EXT),
    plot.yLabelSize = 20, plot.xLabelSize = 20,
    plot.Width = 170, plot.Height = 150
  )
}

## export to results files if needed
svm_training <- ml_dfm[, c("y", svm_rf_selected_features)]
save(
  list = c(
    "svm_m", "svm_m_cv", "svm_training", "svm_nested_cv_fs", "svm_rf_selected_features",
    "rffs_nested_cv_auc", "final_cv_auc", "svm_m_training_svm_roc_auc",
    "dat_transform_param", "CONFIG_LIST"
  ),
  file = paste0("cv_only_", CONFIG_LIST$MAT_FILE_NO_EXT, "_final_svm_model.Rdata")
)

## cat the vairables to export to shell scipt
# cat("\t", dim(raw_sample_dfm), "\n") # line 1: file dimension
# cat("First five variable names: ", names(raw_sample_dfm)[1:5])
if (CORE_OUT_OF_RANGE) {
  cat("WARNING: CPU core number out of range! Set to maximum cores - 1. \n")
  cat("-------------------------------------\n\n")
}
cat("Random State: ", CONFIG_LIST$RANDOM_STATE, "\n")
cat("ML data file summary\n")
cat("-------------------------------------\n")
cat("ML file dimensions: ", dim(ml_dfm), "\n")
cat("Group labels (size): ", orignal_y_summary, "\n")
cat("\n\n")
cat("SVM nested cross validation with rRF-FS\n")
cat("-------------------------------------\n")
svm_nested_cv_fs
cat("\n\n")
cat("SVM modelling\n")
cat("-------------------------------------\n")
svm_m
cat("Total internal cross-validation accuracy: ", svm_m$tot.accuracy / 100, "\n")
cat("Final SVM model saved to file: ", paste0("cv_only_", CONFIG_LIST$MAT_FILE_NO_EXT, "_final_svm_model.Rdata\n"))
cat("\n\n")
cat("SVM permutation test\n")
cat("-------------------------------------\n")
svm_m_perm
cat("Permutation test results saved to file: svm_m.perm.csv\n")
cat("Permutation plot saved to file: svm_m_perm.svm.perm.plot.pdf\n")
cat("\n\n")
cat("CV: ROC-AUC\n")
cat("-------------------------------------\n")
cat("NOTE: Check the SVM results file ", paste0(CONFIG_LIST$MAT_FILE_NO_EXT, "_svm_results.txt"), " for AUC values.\n")
cat("ROC figure saved to file (check SVM result file for AUC value):\n\tsvm_nested_cv_fs.cv_roc.GROUP.pdf, svm_nested_cv_fs.cv_roc_mean.pdf\n\tsvm_m_cv.cv_roc_mean.pdf, svm_m_cv.cv_roc.GROUPNAME.pdf\n\tsvm_m_training.svm.roc.pdf\n")
cat("\n\n")
cat("Clustering analysis\n")
# cat("PCA on SVM selected pairs\n")
cat("-------------------------------------\n")
cat("PCA on CV-SVM-rRF-FS selected features saved to:\n")
cat("\tOn all data:\n")
cat("\t\tbiplot: pca_svm_rffs_all_samples.pca.biplot.pdf\n")
cat("\t\tboxplot: pca_svm_rffs_all_samples.pca.boxplot.pdf\n")
cat("\n\n")
cat("Hierarchical clustering on CV-SVM-rRF-FS selected features saved to:\n")
cat("\tOn all data:\n")
cat("\t\t", paste0(CONFIG_LIST$MAT_FILE_NO_EXT, "_hclust_nestedcv_all_samples_heatmap.pdf"), "\n")
