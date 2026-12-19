# ------ general info ------
## name: ml_svm.R
## purpose: svm modelling featuring rRF-FS

## flags from Rscript
# NOTE: the order of the flags depends on the Rscript command
args <- commandArgs()
# print(args)

# ------ load libraries ------
require(RBioFS)
require(RBioArray)
require(foreach)
require(parallel)
require(limma)

# ------ sys variables --------
# --- warning flags ---
CORE_OUT_OF_RANGE <- FALSE

# --- file name variables ---
DAT_FILE <- args[6] # ML file

# --- directory variables ---
RES_OUT_DIR <- args[8]

# ----- processing varaibles ------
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

#------ config list ------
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
  # below: OPTIONS ARE "BY_Y" AND "BY_FEATURE_PER_Y"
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
  # below: for if to do the univariate redution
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
  # random state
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
setwd(RES_OUT_DIR) # the folder that all the results will be exports to

# ------ load and processed ML data files ------
ml_dfm <- read.csv(file = DAT_FILE, stringsAsFactors = FALSE, check.names = FALSE)
ml_dfm$y <- factor(ml_dfm$y, levels = unique(ml_dfm$y))
input_n_total_features <- ncol(ml_dfm[, !names(ml_dfm) %in% c("sampleid", "y"), drop = FALSE])

# detect non-unique sample IDs (mirrors ml_svm.R; drives the group-aware final
# fit sampleIds and the D8 n_cores force)
has_repeated_sampleid <- length(unique(ml_dfm$sampleid)) < nrow(ml_dfm)
# nofs mode trains on all features; persist the explicit feature list so the
# prediction side can subset new data by model (R-C1 fix, Phase 1 batch 1b)
svm_rf_selected_features <- names(ml_dfm[, !names(ml_dfm) %in% c("sampleid", "y"), drop = FALSE])

# ------ data transformation (CV-only mode) ------
# There is no nested CV in nofs mode: the whole-dataset transform below fits the
# transform on all data, which is the training set of the final model (not a
# leak for the final artifact). The final CV estimate (group_aware_svm_cv) uses
# the raw data with a per-fold transform instead. The fitted parameters are
# stored in dat_transform_param and applied to new data at prediction time.
tr <- load_dat_process_config(RES_OUT_DIR, CONFIG_LIST$MAT_FILE_NO_EXT)
ml_dfm_raw <- ml_dfm # raw copy kept for the group-aware final CV estimate
# pre-initialize so the unconditional save() below never fails on it when both
# transform flags are FALSE (R-H3 fix pattern; mirrors cv_ml_svm.R, this half
# was deferred to Phase 2 batch 2d)
dat_transform_param <- NULL

# ------ SVM modelling ------
# -- whole-dataset transform (CV-only mode; all data = final model training set) --
if (isTRUE(tr$minmax) || isTRUE(tr$zscore)) {
  feat_all <- setdiff(names(ml_dfm), c("sampleid", "y"))
  res_g <- fit_dat_transform(ml_dfm[, feat_all, drop = FALSE], minmax = tr$minmax, zscore = tr$zscore)
  ml_dfm[, feat_all] <- res_g$transformed
  dat_transform_param <- res_g$param
}
# -- sub set the data for modelling --
# if (input_n_total_features == 1) {
#   final_svm_data <- ml_dfm[, !names(ml_dfm) %in% "sampleid"]
# } else {
#   final_svm_data <- ml_dfm[, c("y", svm_rf_selected_features)]
# }
final_svm_data <- ml_dfm[, !names(ml_dfm) %in% "sampleid"]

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
cat("------ CV modelling ------\n")
# no fs only CV
svm_m_cv <- group_aware_svm_cv(
  dfm = ml_dfm_raw,
  k = CONFIG_LIST$SVM_CROSS_K, minmax = tr$minmax, zscore = tr$zscore,
  kernel = CONFIG_LIST$SVM_CV_KERNEL,
  tune.method = CONFIG_LIST$SVM_CV_TUNE_METHOD, tune.cross.k = CONFIG_LIST$SVM_TUNE_CROSS_K,
  tune.boot.n = CONFIG_LIST$SVM_TUNE_BOOT_N,
  parallelComputing = PSETTING, n_cores = CORES,
  clusterType = CPU_CLUSTER,
  verbose = TRUE
)
sink()

# -- permutation test and plotting --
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
# R-M4/M-F8: pre-initialize the save()-list objects below so a failed ROC block
# (now guarded, R-M3) cannot leave them undefined before save()
final_cv_auc <- NA
svm_m_training_svm_roc_auc <- NA
sink(file = paste0(CONFIG_LIST$MAT_FILE_NO_EXT, "_svm_results.txt"), append = TRUE)
# R-M3: guard the ROC block; the handler cats into the results txt (the sink is
# still open when the handler runs) and the sink() below always closes it, so
# no sink leaks and the model still saves
tryCatch(
  {
cat("\n\n------ ROC-AUC results display ------\n")
cat("-- On final CV models --\n")
# cv roc-auc
rbioClass_svm_cv_roc_auc(svm_m_cv,
  plot.smooth = CONFIG_LIST$SVM_ROC_SMOOTH,
  plot.legendSize = CONFIG_LIST$SVM_ROC_LEGEND_SIZE,
  plot.xLabelSize = CONFIG_LIST$SVM_ROC_X_LABEL_SIZE, plot.xTickLblSize = CONFIG_LIST$SVM_ROC_X_TICK_LABEL_SIZE,
  plot.yLabelSize = CONFIG_LIST$SVM_ROC_Y_LABEL_SIZE, plot.yTickLblSize = CONFIG_LIST$SVM_ROC_Y_TICK_LABEL_SIZE,
  plot.Width = CONFIG_LIST$SVM_ROC_WIDTH, plot.Height = CONFIG_LIST$SVM_ROC_HEIGHT,
  verbose = FALSE
)

# mean cv auc with interporlation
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
# M-F3: name-based extraction — key on class NAMES, not positions (a fold whose
# roc object was built over reduced levels would scramble otherwise); a class
# missing in a fold -> NA (na.rm summary stats cover it)
class_universe <- levels(ml_dfm$y)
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
        cat(paste0("ERROR: svm_m_cv_svm_cv_roc_auc[[", j, "]] not found. Skip to next.\n", "\tRef error message: ", e))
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
  error = function(e) cat(paste0("ROC-AUC results display generated error(s)\n", "\tRef error message: ", e, "\n"))
)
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
      n_cores = CORES, randomState = CONFIG_LIST$RANDOM_STATE,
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


# ------ clean up the mess and export -------
## variables for display
orignal_y <- factor(ml_dfm$y, levels = unique(ml_dfm$y))
orignal_y_summary <- foreach(i = 1:length(levels(orignal_y)), .combine = "c") %do%
  paste0(levels(orignal_y)[i], "(", summary(orignal_y)[i], ")")

## export to results files if needed
svm_training <- ml_dfm
save(
  list = c("svm_m", "svm_m_cv", "svm_training", "final_cv_auc", "svm_m_training_svm_roc_auc", "dat_transform_param", "CONFIG_LIST", "svm_rf_selected_features"),
  file = paste0("cv_only_nofs_", CONFIG_LIST$MAT_FILE_NO_EXT, "_final_svm_model.Rdata")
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
cat("SVM modelling with nested cross-valdation\n")
cat("-------------------------------------\n")
svm_m
cat("Total internal cross-validation accuracy: ", svm_m$tot.accuracy / 100, "\n")
cat("Final SVM model saved to file: ", paste0("cv_only_nofs_", CONFIG_LIST$MAT_FILE_NO_EXT, "_final_svm_model.Rdata\n"))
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
cat("ROC figure saved to file (check SVM result file for AUC value): svm_m.svm.roc.pdf\n")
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
