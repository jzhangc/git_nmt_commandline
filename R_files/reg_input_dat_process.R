# ------ general info ------
## name: mat_process.R
## purpose: load and process mat files

## flags from Rscript
args <- commandArgs()
# print(args)

# ------ load libraries ------
require(foreach)
require(RBioFS)
require(R.matlab) # to read .mat files

# ------ sys variables ------
# --- file name variables ---
MAT_FILE <- args[6]
ANNOT_FILE <- args[8]

# --- directory variables ---
# FIG_OUT_DIR
RES_OUT_DIR <- args[11]

# # --- mata data input variables ---
# SAMPLEID_VAR <- args[9]
# Y_VAR <- args[10]
# MINMAX_NORM <- args[12]
# ZSCORE_STAND <- args[13]

# ------ config list ------
DAT_PROCESS_CONFIG <- list(
  MAT_FILE_NO_EXT = args[7],
  SAMPLEID_VAR = args[9],
  Y_VAR = args[10],
  MINMAX_NORM = eval(parse(text = args[12])),
  ZSCORE_STAND = eval(parse(text = args[13]))
)

# ------ set the output directory as the working directory ------
setwd(RES_OUT_DIR) # the folder that all the results will be exports to


# ------ load mat file ------
raw <- readMat(MAT_FILE)
raw <- raw[[1]]
raw_dim <- dim(raw)

# ------ load annotation file (meta data) ------
annot <- read.csv(file = ANNOT_FILE, stringsAsFactors = FALSE, check.names = FALSE)
if (!all(c(DAT_PROCESS_CONFIG$SAMPLEID_VAR, DAT_PROCESS_CONFIG$Y_VAR) %in% names(annot))) {
  cat("none_existent")
  quit()
}
if (nrow(annot) != raw_dim[3]) {
  cat("unequal_length")
  quit()
}
if (any(is.na(unique(annot[, DAT_PROCESS_CONFIG$Y_VAR])))) {
  cat("na_values")
  quit()
}
if (length(unique(annot[, DAT_PROCESS_CONFIG$Y_VAR])) == 1) {
  cat("single_value")
  quit()
}
if (!is.numeric(annot[, DAT_PROCESS_CONFIG$Y_VAR])) {
  cat("non_numeric_y")
  quit()
}

y <- annot[, DAT_PROCESS_CONFIG$Y_VAR]
sampleid <- annot[, DAT_PROCESS_CONFIG$SAMPLEID_VAR]

# ------ process the mat file with the mata data ------
raw_sample <- foreach(i = 1:raw_dim[3], .combine = "rbind") %do% {
  tmp <- raw[, , i]
  colnames(tmp) <- as.character(seq(ncol(tmp)))
  rownames(tmp) <- as.character(seq(ncol(tmp)))
  pair <- paste(rownames(tmp)[row(tmp)[upper.tri(tmp)]], colnames(tmp)[col(tmp)[upper.tri(tmp)]], sep = "_")
  sync.value <- tmp[upper.tri(tmp)]
  names(sync.value) <- pair
  sync.value
}
raw_sample_dfm <- data.frame(sampleid = sampleid, y = y, raw_sample, row.names = NULL)
colnames(raw_sample_dfm)[-c(1:2)] <- dimnames(raw_sample)[[2]]
feature_dat <- raw_sample_dfm[, -c(1:2)]
id_dat <- raw_sample_dfm[, c(1:2)]

# NOTE: min-max normalization and z-score centering are intentionally NOT applied here.
# They must be fit on the training set only, then applied to the test set, to avoid
# data leakage. The regression ML scripts (reg_ml_svm.R, reg_ml_svm_nofs.R) fit the
# transform after the train/test split using the same flags stored in DAT_PROCESS_CONFIG.

# -- data output --
raw_sample_dfm_output <- cbind(id_dat, feature_dat)

# ------ export and clean up the mess ------
## export to results files if needed
write.csv(file = paste0(DAT_PROCESS_CONFIG$MAT_FILE_NO_EXT, "_2D.csv"), raw_sample_dfm_output, row.names = FALSE)
save(DAT_PROCESS_CONFIG, file = paste0(DAT_PROCESS_CONFIG$MAT_FILE_NO_EXT, "_data_processing_config.RData"))

## cat the vairables to export to shell scipt
cat("\tMat file dimensions: ", raw_dim, "\n") # line 1: input mat file dimension
