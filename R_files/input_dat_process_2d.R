# ------ general info ------
## name: mat_process.R
## purpose: load and process mat files

## flags from Rscript
args <- commandArgs()
# print(args)

# ------ load libraries ------
require(foreach)
require(RBioFS)

# ------ sys variables --------
# --- file name variables ---
CSV_2D_FILE <- args[6]

# --- directory variables ---
RES_OUT_DIR <- args[10]

# ------ config list ------
DAT_PROCESS_CONFIG <- list(
  CSV_2D_FILE_NO_EXT = args[7],
  SAMPLEID_VAR = args[8],
  GROUP_VAR = args[9],
  MINMAX_NORM = eval(parse(text = args[11])),
  ZSCORE_STAND = eval(parse(text = args[12])),
  CONTRAST = args[13]
)

# ------ set the output directory as the working directory ------
setwd(RES_OUT_DIR) # the folder that all the results will be exports to

# ------ load file ------
# --- load data ---
raw_csv <- read.csv(file = CSV_2D_FILE, stringsAsFactors = FALSE, check.names = FALSE)
raw_dim <- dim(raw_csv)

if (!all(c(DAT_PROCESS_CONFIG$SAMPLEID_VAR, DAT_PROCESS_CONFIG$GROUP_VAR) %in% names(raw_csv))) {
  cat("none_existent")
  quit()
}
if (length(which(!complete.cases(raw_csv))) > 0) {
  cat("na_values")
  quit()
}
if (length(unique(raw_csv[, DAT_PROCESS_CONFIG$GROUP_VAR])) == 1) {
  cat("single_value")
  quit()
}
sample_group <- factor(raw_csv[, DAT_PROCESS_CONFIG$GROUP_VAR], levels = unique(raw_csv[, DAT_PROCESS_CONFIG$GROUP_VAR]))
sample_group_names <- unique(as.character(sample_group))
sampleid <- raw_csv[, DAT_PROCESS_CONFIG$SAMPLEID_VAR]

# --- load and process contrast ---
contra_string <- unlist(strsplit(DAT_PROCESS_CONFIG$CONTRAST, split = ","))
contra_string <- gsub(" ", "", contra_string, fixed = TRUE) # remove all the white space
pasted_contrast <- paste0(contra_string, collapse = "-")
contrast_group_names <- unique(unlist(strsplit(pasted_contrast, split = "-", fixed = TRUE)))
if (!all(contrast_group_names  %in% sample_group_names)) {
  cat("contrast_none_existent")
  # R-L1/B-N4: quit like the conn twin (input_dat_process.R); without it R
  # keeps printing, the shell's first-line sentinel exact-match misses it, and
  # the pipeline dies far from the cause
  quit()
}

# ------ process the file with the mata data ------
# group <- sample_group
# single-column inputs drop to a vector without drop=FALSE, which made the
# names() replacement below fail with "replacement has length zero"
# (new blocker found by the Phase 1 P4 smoke; fix approved for batch 1d)
feat_cols <- setdiff(names(raw_csv), c(DAT_PROCESS_CONFIG$SAMPLEID_VAR, DAT_PROCESS_CONFIG$GROUP_VAR))
raw_sample_dfm <- data.frame(sampleid = sampleid, y = sample_group, raw_csv[, feat_cols, drop = FALSE], row.names = NULL)
names(raw_sample_dfm)[-c(1:2)] <- names(raw_csv[, feat_cols, drop = FALSE])
feature_dat <- raw_sample_dfm[, -c(1:2), drop = FALSE]
id_dat <- raw_sample_dfm[, c(1:2)]
# -- free memory --
rm(raw_csv)

# -- remove columns with only the same value --
drop_cols <- names(feature_dat)[which(!vapply(feature_dat, function(x) length(unique(x)) > 1, logical(1L)))]
feature_dat <- feature_dat[, !names(feature_dat) %in% drop_cols, drop = FALSE]
# raw_sample_dfm[, -c(1:2)] <- raw_sample_dfm[, -c(1:2)][vapply(raw_sample_dfm[, -c(1:2)], function(x) length(unique(x)) > 1, logical(1L))] # remove columns with only the same value

# NOTE: min-max normalization and z-score centering are intentionally NOT applied here.
# They must be fit on the training set only, then applied to the test set, to avoid
# data leakage. The ML scripts (ml_svm.R, ml_svm_nofs.R) fit the transform after the
# train/test split using the same flags stored in DAT_PROCESS_CONFIG.

# -------- data output --------
# --- output data ---
raw_sample_dfm_output <- cbind(id_dat, feature_dat)

# --- output data sorting ---
rem_group_names <- sample_group_names[!sample_group_names %in% contrast_group_names]
if (length(rem_group_names) > 0)  {
  order_group_names <- c(contrast_group_names, rem_group_names)
} else {
  order_group_names <- contrast_group_names
}
new_group_order <- order(factor(sample_group, levels = order_group_names, ordered = TRUE))
raw_sample_dfm_output <- raw_sample_dfm_output[new_group_order, ]  # sorting

# ------ export and clean up the mess ------
## export to results files if needed
write.csv(file = paste0(DAT_PROCESS_CONFIG$CSV_2D_FILE_NO_EXT, "_2D.csv"), raw_sample_dfm_output, row.names = FALSE)
save(list = "DAT_PROCESS_CONFIG", file = paste0(DAT_PROCESS_CONFIG$CSV_2D_FILE_NO_EXT, "_data_processing_config.RData"))

# free memory
rm(raw_sample_dfm)

## set up additional variables for cat
group_summary <- foreach(i = 1:length(levels(sample_group)), .combine = "c") %do%
  paste0(levels(sample_group)[i], "(", summary(sample_group)[i], ")")

## cat the vairables to export to shell scipt
cat("\tSample groups (size): ", group_summary, "\n") # line 1: input raw_csv file groupping info
cat("\tInput file dimensions (w annot vars): ", raw_dim, "\n") # line 2: input dat file dimension
