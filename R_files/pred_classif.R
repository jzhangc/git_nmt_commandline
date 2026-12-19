# ------ general info ------
## name: pred_classif.R
## purpose: load and process mat file for prediction
## Make sure to have 3 dimensions for the mat data, even when there is only one matrix, e.g. 90x90x1

## flags from Rscript
args <- commandArgs(trailingOnly = TRUE)
# print(args)

# ------ load libraries ------
require(foreach)
require(RBioFS)
require(R.matlab) # to read .mat files
require(parallel)
require(doParallel)

# ------ sys variables ------
# --- file name variables ---
DAT_FILE <- args[1] 

# --- model file ---
MODEL_FILE <- args[2]

# --- directory variables ---
# FIG_OUT_DIR
RES_OUT_DIR <- args[3]

# --- SVM setting ---
# NOTE (M-F5/R-M10): the former center-scale config knob (old args[4]) was
# inert (parsed, never referenced) and has been removed; args are renumbered.
# Re-centering newdata with the training parameters is ALWAYS applied by
# rbioClass_svm_predict's center.scale.newdata = TRUE default, which is the
# statistically correct behavior; no knob is needed.
PROBABILITY_METHOD <- args[4]

# --- parallel computing ---
PSETTING <- eval(parse(text = args[5]))
CORES <- as.numeric(args[6])
if (PSETTING && CORES > parallel::detectCores()) {
  CORE_OUT_OF_RANGE <- TRUE
  CORES <- parallel::detectCores() - 1
}
CPU_CLUSTER <- args[7]

# --- plotting settings ---
PIE_WIDTH <- as.numeric(args[8])
PIE_HEIGHT <- as.numeric(args[9])

# absolutize before setwd: cwd changes below, so all repo-relative or
# OUT_DIR-relative args must be resolved while cwd is still the repo root
RES_OUT_DIR <- normalizePath(RES_OUT_DIR, mustWork = FALSE)
DAT_FILE <- normalizePath(DAT_FILE, mustWork = FALSE)
MODEL_FILE <- normalizePath(MODEL_FILE, mustWork = FALSE)

# ------ set the output directory as the working directory ------
setwd(RES_OUT_DIR)  # the folder that all the results will be exports to

# ------ load the model file ------
load(MODEL_FILE)

# ------ load data file ------
raw_sample_dfm <- read.csv(file = DAT_FILE, stringsAsFactors = FALSE, check.names = FALSE)

if (!exists("svm_rf_selected_features")) {
  # legacy nofs models (pre-2026-12-15) do not persist the feature list;
  # nofs models use all features, so fall back to every non-id column.
  warning("svm_rf_selected_features not found in model; falling back to all input features (legacy model).", call. = FALSE)
  svm_rf_selected_features <- names(raw_sample_dfm)[names(raw_sample_dfm) != "sampleid"]
}

# ------ subset features according to model ----
if (!all(svm_rf_selected_features %in% names(raw_sample_dfm)[-1])){
  cat("feature_error")
  quit()
} else {
  # reindex by the model's persisted feature list: rbioClass_svm_predict feeds
  # newdata positionally (ncol check only, no name matching), so CSV column
  # order must not leak into the model matrix (R-M11). drop=FALSE keeps
  # single-feature models a data.frame so rownames()/x[i,] keep working
  # (N-P3-1).
  x <- raw_sample_dfm[, svm_rf_selected_features, drop = FALSE]
  rownames(x) <- raw_sample_dfm$sampleid
  dat_subset <- data.frame(sampleid = rownames(x), x, check.names = FALSE)
  sampleid_pred <- rownames(x)
}

# ------ export and clean up the mess --------
# export to results files if needed
write.csv(file = paste0(RES_OUT_DIR, "/", "data_subset.csv"), dat_subset, row.names = FALSE)

# ------ predict ------
# x[i, , drop = FALSE] (N-P3-1): a single-column data.frame slice drops to a
# plain vector without drop=FALSE, and rbioClass_svm_predict rejects anything
# that is not a matrix/data.frame
if (PSETTING) {
  cl <- makeCluster(CORES, type = CPU_CLUSTER)
  registerDoParallel(cl)
  dummy <- foreach(i = 1:nrow(x), .packages = "RBioFS") %dopar% {
    rbioClass_svm_predict(object = svm_m,
                          newdata = x[i, , drop = FALSE],
                          export.name = "pred_x", sampleID.vector = rownames(x[i, , drop = FALSE]),
                          prob.method = PROBABILITY_METHOD, verbose = FALSE)
    rbioUtil_classplot(pred.obj = pred_x_svm_predict,
                      export.name = rownames(x[i, , drop = FALSE]),
                      plot.Width = PIE_WIDTH, plot.Height = PIE_HEIGHT,
                      verbose = FALSE)
  }
  stopCluster(cl)
} else {
  dummy <- foreach(i = 1:nrow(x), .packages = "RBioFS") %do% {
    rbioClass_svm_predict(object = svm_m,
                          newdata = x[i, , drop = FALSE],
                          export.name = "pred_x", sampleID.vector = rownames(x[i, , drop = FALSE]),
                          prob.method = PROBABILITY_METHOD, verbose = FALSE)
    rbioUtil_classplot(pred.obj = pred_x_svm_predict,
                      export.name = rownames(x[i, , drop = FALSE]),                      
                      plot.Width = PIE_WIDTH, plot.Height = PIE_HEIGHT,
                      verbose = FALSE)
    }
}

# ------ display messages so far ------
# cat the samples predicted
cat(sampleid_pred, "\n") # line 3: input mat file dimension
