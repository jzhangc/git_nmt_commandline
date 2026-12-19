# ------ general info ------
## name: pred_dat_process.R
## purpose: load and process mat file for prediction
## Make sure to have 3 dimensions for the mat data, even when there is only one matrix, e.g. 90x90x1

## flags from Rscript
args <- commandArgs(trailingOnly = TRUE)
# print(args)

# ------ load libraries ------
require(foreach)
require(R.matlab) # to read .mat files

# ------ sys variables ------
# --- file name variables ---
MAT_FILE <- args[1]
MAT_FILE_NO_EXT <- args[2]

# --- mata data input variables ---
ANNOT_FILE <- args[3]
SAMPLEID_VAR <- args[4]

# --- directory variables ---
# FIG_OUT_DIR
RES_OUT_DIR <- args[5]

# --- other config variables ---
MODEL_FILE <- args[6]
# --- opt-out for the transform-provenance check (D5) ---
# args[7] is the legacy "--save" placeholder; the opt-out flag is the trailing arg.
# Explicit TRUE/FALSE check (review M1): a malformed/missing value must fail with
# a descriptive error, not an opaque eval(parse()) crash or a silent isTRUE() FALSE
if (is.na(args[8]) || !(args[8] %in% c("TRUE", "FALSE"))) {
  stop("allow_untransformed_pred (trailing pred-config argument) must be TRUE or FALSE; got: ",
       if (is.na(args[8])) "<missing>" else args[8], call. = FALSE)
}
ALLOW_UNTRANSFORMED <- identical(args[8], "TRUE")
load(MODEL_FILE)
# R-M14: safe config read, AFTER load() (exists() must see the loaded model
# objects). DAT_PROCESS_CONFIG is absent in models not produced through the
# training shells (legacy, manual merges, plsda models); the old unconditional
# deref crashed at load time and the values were never used.
HAS_DAT_CONFIG <- exists("DAT_PROCESS_CONFIG") && !is.null(DAT_PROCESS_CONFIG)
MINMAX_NORM  <- if (HAS_DAT_CONFIG) isTRUE(DAT_PROCESS_CONFIG$MINMAX_NORM)  else NA
ZSCORE_STAND <- if (HAS_DAT_CONFIG) isTRUE(DAT_PROCESS_CONFIG$ZSCORE_STAND) else NA

# ------ load leak-free data transformation helpers ------
# cwd is the repo root before setwd below, so the relative path resolves
source("R_files/dat_transform.R")

# absolutize before setwd: cwd changes below, so all repo-relative or
# OUT_DIR-relative args must be resolved while cwd is still the repo root
RES_OUT_DIR <- normalizePath(RES_OUT_DIR, mustWork = FALSE)
MAT_FILE <- normalizePath(MAT_FILE, mustWork = FALSE)
ANNOT_FILE <- normalizePath(ANNOT_FILE, mustWork = FALSE)

# ------ set the output directory as the working directory ------
setwd(RES_OUT_DIR) # the folder that all the results will be exports to

# ------ load mat file ------
raw <- readMat(MAT_FILE)
raw <- raw[[1]]
raw_dim <- dim(raw)

# ------ load annotation file (meta data) ------
annot <- read.csv(file = ANNOT_FILE, stringsAsFactors = FALSE, check.names = FALSE)

if (!all(SAMPLEID_VAR %in% names(annot))) {
  cat("none_existent")
  quit()
}
if (nrow(annot) != raw_dim[3]) {
  cat("unequal_length")
  quit()
}
sampleid <- annot[, SAMPLEID_VAR]

# ------ process the mat file ------
raw_sample <- foreach(i = 1:raw_dim[3], .combine = "rbind") %do% {
  tmp <- raw[, , i]
  colnames(tmp) <- as.character(seq(ncol(tmp)))
  rownames(tmp) <- as.character(seq(ncol(tmp)))
  pair <- paste(rownames(tmp)[row(tmp)[upper.tri(tmp)]], colnames(tmp)[col(tmp)[upper.tri(tmp)]], sep = "_")
  sync.value <- tmp[upper.tri(tmp)]
  names(sync.value) <- pair
  sync.value
}
if (is.null(nrow(raw_sample))) { # one entry only
  raw_sample_dfm <- data.frame(as.list(raw_sample))
  names(raw_sample_dfm) <- names(raw_sample)
} else {
  raw_sample_dfm <- raw_sample
}
raw_sample_dfm <- data.frame(sampleid = sampleid, raw_sample_dfm, row.names = NULL, check.names = FALSE)
# apply the transform FIT ON THE TRAINING SET (dat_transform_param, loaded from the
# model) instead of re-fitting on the new batch: re-fitting would (a) leak
# new-batch statistics into the model and (b) be inconsistent with the trained
# model. apply_dat_transform matches columns by name, so only known features are
# transformed; the sampleid column is left untouched.
# M-F10: a missing dat_transform_param must never silently skip the transform
# (untransformed prediction against a transform-trained model = wrong
# probabilities). Decision table D1 (Phase 3 fix plan §4.4):
if (exists("dat_transform_param") && !is.null(dat_transform_param)) {
  feat_cols_p <- setdiff(names(raw_sample_dfm), "sampleid")
  if (length(feat_cols_p) > 0) {
    raw_sample_dfm[, feat_cols_p] <- apply_dat_transform(raw_sample_dfm[, feat_cols_p, drop = FALSE], dat_transform_param)
  }
} else if ((isTRUE(MINMAX_NORM) || isTRUE(ZSCORE_STAND)) || !HAS_DAT_CONFIG) {
  # provenance conflict (config demanded a transform but the model carries no
  # params) or unverifiable provenance (config absent entirely)
  if (!ALLOW_UNTRANSFORMED) {
    stop("Model '", MODEL_FILE, "' carries no dat_transform_param although the training config requested a transform (or the model's provenance cannot be verified). Predicting untransformed would produce wrong probabilities. Retrain through the training shell, re-merge DAT_PROCESS_CONFIG, or set allow_untransformed_pred=TRUE to proceed anyway.", call. = FALSE)
  }
  warning("allow_untransformed_pred=TRUE: proceeding WITHOUT the training transform for '", MODEL_FILE, "'. Predictions are expected to be wrong if the model was transform-trained.", call. = FALSE)
} else {
  # config present, both flags FALSE: legitimately untransformed model
  message("NOTE: model trained without transform (both flags FALSE); predicting on raw features.")
}

# ------ export and clean up the mess --------
## export to results files if needed
write.csv(file = paste0(RES_OUT_DIR, "/", MAT_FILE_NO_EXT, "_2D.csv"), raw_sample_dfm, row.names = FALSE)

# ------ display messages so far ------
# cat the variables to export to shell script
cat("\tMat file dimensions: ", raw_dim, "\n") # line 2: input mat file dimension
cat("\tSamples to predict: ", nrow(raw_sample_dfm), "\n")