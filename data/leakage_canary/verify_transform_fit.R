# verify_transform_fit.R
# Usage: Rscript verify_transform_fit.R <OUTPUT_dir> <base_no_ext> <mode>
#   mode: "regular" -> expect dat_transform_param fitted on the TRAINING rows only
#         "cvonly"  -> expect dat_transform_param fitted on the WHOLE dataset
#                      (correct for the final model in CV-only mode: all data = training)
#
# Method (deterministic): the model RData persists svm_training (the transformed
# training rows: y + features) and dat_transform_param (fmin/fmax/fmean per
# feature). Inverting the persisted transform on svm_training recovers the RAW
# training rows, which are matched back to the raw <base>_2D.csv by exact value.
# The persisted fmin/fmax/fmean are then compared against (a) the statistics of
# the recovered training rows and (b) the statistics of the whole raw dataset.
args <- commandArgs(TRUE)
if (length(args) != 3) stop("usage: verify_transform_fit.R <OUTPUT_dir> <base_no_ext> <mode>")
out_dir <- args[1]; base <- args[2]; mode <- args[3]
stopifnot(mode %in% c("regular", "cvonly"))

model_files <- c(paste0(base, "_final_svm_model.Rdata"),
                 paste0("nofs_", base, "_final_svm_model.Rdata"),
                 paste0("cv_only_", base, "_final_svm_model.Rdata"),
                 paste0("cv_only_nofs_", base, "_final_svm_model.Rdata"))
existing <- file.path(out_dir, model_files[file.exists(file.path(out_dir, model_files))])
if (length(existing) == 0) stop(paste0("no model RData found in ", out_dir, "; tried:\n", paste(model_files, collapse = "\n")))
model_file <- existing[1]
e <- new.env()
load(file = model_file, envir = e)
param <- e$dat_transform_param
svm_training <- e$svm_training
stopifnot(!is.null(param), !is.null(svm_training))

raw <- read.csv(file.path(out_dir, paste0(base, "_2D.csv")), stringsAsFactors = FALSE, check.names = FALSE)
feat_cols <- param$features
xt <- as.matrix(svm_training[, feat_cols, drop = FALSE])

# invert: forward order is minmax then zscore (centering)
# NOTE: per-column ops — a length-ncol vector multiplied against the whole matrix
# would be recycled column-major (R) and scramble every row except by accident.
raw_rec <- xt
if (isTRUE(param$zscore)) raw_rec <- sweep(raw_rec, 2, param$fmean[feat_cols], "+")
if (isTRUE(param$minmax)) {
  for (j in seq_along(feat_cols)) {
    raw_rec[, j] <- raw_rec[, j] * (param$fmax[feat_cols[j]] - param$fmin[feat_cols[j]]) + param$fmin[feat_cols[j]]
  }
}

raw_mat <- as.matrix(raw[, feat_cols, drop = FALSE])
tol <- 1e-8
train_idx <- integer(nrow(raw_rec))
for (i in seq_len(nrow(raw_rec))) {
  # per-row comparison: raw_mat - row vector would be recycled column-major
  # over the whole matrix and scramble the distances
  d <- apply(raw_mat, 1, function(r) max(abs(r - raw_rec[i, ])))
  hits <- which(d < tol)
  if (length(hits) == 0) stop(paste0("FAILED to match training row ", i, " back to raw data (max diff ", max(d), ")"))
  train_idx[i] <- hits[1]
}
train_idx <- unique(train_idx)
stopifnot(length(train_idx) == nrow(svm_training))
# sanity: labels of recovered training rows equal svm_training$y
stopifnot(all(raw$y[train_idx] == svm_training$y))

st_train <- list(fmin = apply(raw_mat[train_idx, ], 2, min),
                 fmax = apply(raw_mat[train_idx, ], 2, max),
                 fmean = colMeans(raw_mat[train_idx, ]))
st_all <- list(fmin = apply(raw_mat, 2, min),
               fmax = apply(raw_mat, 2, max),
               fmean = colMeans(raw_mat, ))

expect <- if (mode == "regular") st_train else st_all
expect_name <- if (mode == "regular") "TRAINING-ONLY fit" else "WHOLE-DATASET fit (correct in CV-only mode)"

cat("mode:", mode, "| features:", length(feat_cols),
    "| recovered training rows:", length(train_idx), "of", nrow(raw), "\n")
ok <- TRUE
for (j in feat_cols) {
  for (stat in c("fmin", "fmax", "fmean")) {
    if (stat == "fmean" && !isTRUE(param$zscore)) next
    obs <- param[[stat]][j]
    exp_v <- expect[[stat]][j]
    alt <- st_all[[stat]][j]
    same_exp <- isTRUE(all.equal(obs, exp_v, tolerance = 1e-9))
    same_alt <- isTRUE(all.equal(obs, alt, tolerance = 1e-9))
    tag <- if (same_exp) "PASS" else "FAIL"
    note <- ""
    if (!same_exp && same_alt) note <- "  <-- matches the OTHER dataset (LEAK)"
    if (same_exp && same_alt) note <- "  (indistinguishable: extreme rows all on the expected side)"
    if (!same_exp) ok <- FALSE
    cat(sprintf("  %-6s %-12s obs=%-12.6g expected(%s)=%-12.6g%s\n", tag, stat, obs, stat, exp_v, note))
  }
}
cat(if (ok) paste0("RESULT: dat_transform_param matches the ", expect_name, " as required. PASS\n")
    else "RESULT: MISMATCH — transform parameters do not match the expected fit. FAIL\n")
if (!ok) quit(status = 1)
