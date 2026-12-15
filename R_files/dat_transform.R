# ------ general info ------
## name: dat_transform.R
## purpose: leak-free data transformation helpers.
## Fit the transform (min-max normalization and/or z-score centering) on the
## training set only, then apply the SAME fitted parameters to the test set and to
## new data at prediction time. This prevents test/prediction statistics from
## leaking into the model.

# fit_dat_transform: compute per-feature transform parameters from X and return the
# transformed X together with the fitted parameters.
# X: numeric data frame, rows = samples, cols = features
# minmax: logical, apply per-feature min-max normalization first
# zscore: logical, apply per-feature centering (mean subtraction, scale = FALSE)
#          on the (optionally min-max) normalized data
fit_dat_transform <- function(X, minmax = FALSE, zscore = FALSE) {
  X <- as.data.frame(X)
  feat_names <- names(X)
  fmin <- apply(X, 2, min)
  fmax <- apply(X, 2, max)
  Xout <- as.matrix(X)
  if (isTRUE(minmax)) {
    for (j in seq_along(feat_names)) {
      Xout[, j] <- (Xout[, j] - fmin[j]) / (fmax[j] - fmin[j])
    }
  }
  fmean <- rep(NA_real_, length(feat_names))
  if (isTRUE(zscore)) {
    fmean <- colMeans(Xout)
    for (j in seq_along(feat_names)) {
      Xout[, j] <- Xout[, j] - fmean[j]
    }
  }
  out <- data.frame(Xout, row.names = NULL, check.names = FALSE)
  names(out) <- feat_names
  param <- list(
    features = feat_names,
    fmin = fmin,
    fmax = fmax,
    fmean = fmean,
    minmax = isTRUE(minmax),
    zscore = isTRUE(zscore)
  )
  return(list(transformed = out, param = param))
}

# apply_dat_transform: apply previously fitted parameters to new data X.
# Columns are matched by NAME against the fitted feature set. Columns present in X
# but absent from the fitted set are returned unchanged (used at prediction time).
apply_dat_transform <- function(X, param) {
  X <- as.data.frame(X)
  feat_names <- names(X)
  Xout <- as.matrix(X)
  for (fn in param$features) {
    if (fn %in% feat_names) {
      col <- Xout[, fn]
      if (param$minmax) {
        Xout[, fn] <- (col - param$fmin[fn]) / (param$fmax[fn] - param$fmin[fn])
      }
      if (param$zscore) {
        Xout[, fn] <- Xout[, fn] - param$fmean[fn]
      }
    }
  }
  out <- data.frame(Xout, row.names = NULL, check.names = FALSE)
  names(out) <- feat_names
  return(out)
}

# transform_train_test: fit the transform on the training feature columns only,
# then apply the SAME fitted parameters to the test feature columns. This is the
# core leak-free split-aware transform.
# training/test: data.frames that may include the "sampleid" and "y" columns, which
#                are preserved (only feature columns are transformed).
# minmax/zscore: logical flags (read from the data processing config).
# returns list(train = transformed training df, test = transformed test df,
#              param = fitted parameters). test may be NULL (CV-only mode).
transform_train_test <- function(training, test = NULL, minmax = FALSE, zscore = FALSE) {
  feat_cols <- setdiff(names(training), c("sampleid", "y"))
  param <- NULL
  if (length(feat_cols) > 0) {
    fit <- fit_dat_transform(training[, feat_cols, drop = FALSE], minmax = minmax, zscore = zscore)
    training[, feat_cols] <- fit$transformed
    param <- fit$param
    if (!is.null(test) && length(feat_cols) > 0) {
      te_cols <- intersect(feat_cols, names(test))
      if (length(te_cols) > 0) {
        test[, te_cols] <- apply_dat_transform(test[, te_cols, drop = FALSE], param)
      }
    }
  }
  return(list(train = training, test = test, param = param))
}

# make_cv_folds: stratified K-fold assignment that is group-aware when sample
# IDs repeat (multiple rows per sample).
# - unique sampleids: row-level folds stratified by class (legacy behaviour)
# - repeated sampleids: every unique sampleid is assigned to exactly one fold,
#   stratified by that sample's (single) class label, so no sample's rows are
#   split across folds.
# - numeric (continuous) y (regression): class stratification is not defined,
#   so balanced random folds with the same group-awareness rules (see below).
make_cv_folds <- function(sampleids, y, k) {
  # Continuous (regression) y: class stratification is not defined for a
  # continuous response, so use balanced random folds: row-level for unique
  # sampleids, group-level (every unique sampleid in exactly one fold) for
  # repeated sampleids. Classification callers pass factor y and fall
  # through to the stratified path below.
  if (is.numeric(y)) {
    if (length(unique(sampleids)) == length(sampleids)) {
      return(sample(rep_len(1:k, length(sampleids))))
    }
    g <- unique(sampleids)
    return(sample(rep_len(1:k, length(g)))[match(sampleids, g)])
  }
  y <- factor(y)
  if (length(unique(sampleids)) == length(sampleids)) {
    folds <- integer(length(y))
    for (l in levels(y)) {
      idx <- which(y == l)
      idx <- idx[sample(length(idx))]
      folds[idx] <- rep_len(1:k, length(idx))
    }
  } else {
    g <- unique(sampleids)
    gy <- y[!duplicated(sampleids)]
    folds_g <- integer(length(g))
    for (l in levels(y)) {
      gl <- g[gy == l]
      gl <- gl[sample(length(gl))]
      folds_g[match(gl, g)] <- rep_len(1:k, length(gl))
    }
    folds <- folds_g[match(sampleids, g)]
  }
  return(folds)
}

# group_aware_svm_cv: leak-free, group-aware single-level CV estimate of the
# final model. Replaces rbioClass_svm_cv, whose outer folds are row-level
# (rows of the same sample can land on both sides of a fold) and whose input
# already carries a transform fitted outside the folds. Here, per fold:
#   1. the minmax/zscore transform is fit on the fold's training rows only,
#   2. the model is trained on the fold's training rows (group-aware inner
#      tuning CV via sampleIds),
#   3. predictions are collected on the held-out fold.
# dfm: data.frame with columns "y", "sampleid" and (a subset of) the feature
#      columns, in RAW (untransformed) form.
# Returns an object of class "rbiosvm_cv" with the same cv.models structure
# (cv_test_data / cv_svm_model / cv.accuracy per fold, named cv_fold_i) that
# rbioClass_svm_cv_roc_auc and rbioClass_svm_cv_roc_auc_mean expect.
# Supports classification (factor y; per-fold accuracy) and regression
# (numeric y; the 'accuracy' fields hold per-fold RMSE, model.type =
# "regression", metric = "rmse").
group_aware_svm_cv <- function(dfm, k, minmax = FALSE, zscore = FALSE,
                               kernel = "radial", tune.method = "cross",
                               tune.cross.k = 10, tune.boot.n = 10,
                               parallelComputing = FALSE, n_cores = 1,
                               clusterType = "FORK", verbose = FALSE) {
  is_reg <- is.numeric(dfm$y)
  y <- if (is_reg) dfm$y else droplevels(dfm$y) # droplevels is a no-op for factors without unused levels; numeric y skips it
  feat_cols <- setdiff(names(dfm), c("y", "sampleid"))
  has_grp <- length(unique(dfm$sampleid)) < nrow(dfm)
  folds <- make_cv_folds(dfm$sampleid, y, k)
  cv.list <- vector(mode = "list", length = k)
  accu <- numeric(k)
  for (i in 1:k) {
    tr_i <- dfm[folds != i, ]
    te_i <- dfm[folds == i, ]
    if (nrow(tr_i) == 0 || nrow(te_i) == 0) {
      # fold is empty (fewer samples than folds): mark as error, consumers skip
      err <- try(stop(paste0("CV fold ", i, " is empty.")), silent = TRUE)
      class(err) <- "simpleError"
      cv.list[[i]] <- err
      accu[i] <- NA
      next
    }
    Xtr <- tr_i[, feat_cols, drop = FALSE]
    Xte <- te_i[, feat_cols, drop = FALSE]
    if (isTRUE(minmax) || isTRUE(zscore)) {
      fit_i <- fit_dat_transform(Xtr, minmax = minmax, zscore = zscore)
      Xtr <- fit_i$transformed
      Xte <- apply_dat_transform(Xte, fit_i$param)
    }
    cv_m <- rbioClass_svm(
      x = Xtr, y = if (is_reg) tr_i$y else factor(tr_i$y, levels = levels(y)),
      center.scale = FALSE, kernel = kernel, svm.cross.k = 0,
      tune.method = tune.method, tune.cross.k = tune.cross.k, tune.boot.n = tune.boot.n,
      sampleIds = if (has_grp) tr_i$sampleid else NULL,
      n_cores = n_cores, verbose = FALSE
    )
    pred <- predict(cv_m, newdata = Xte)
    if (is_reg) {
      # continuous y: per-fold RMSE (the 'accuracy' fields hold RMSE for
      # regression; no in-repo consumer relies on the classification meaning)
      accu[i] <- sqrt(mean((pred - te_i$y)^2))
    } else {
      accu[i] <- mean(pred == te_i$y)
    }
    cv_test_data <- te_i[, "y", drop = FALSE]
    cv_test_data[, feat_cols] <- Xte
    cv.list[[i]] <- list(cv_svm_model = cv_m, cv.accuracy = accu[i], cv_test_data = cv_test_data)
  }
  names(cv.list) <- paste0("cv_fold_", 1:k)
  if (verbose) {
    cat("Group-aware CV folds: ",
        ifelse(has_grp, "ON (sampleid-level)", "OFF (row-level, unique sample IDs)"), "\n")
  }
  valid <- which(is.finite(accu))
  out <- list(
    cv.fold = folds,
    model.type = if (is_reg) "regression" else "classification",
    metric = if (is_reg) "rmse" else "accuracy",
    tot.accuracy.summary = if (length(valid) > 1)
      c(mean(accu[valid]), sd(accu[valid]), sd(accu[valid]) / sqrt(length(valid)))
    else if (length(valid) == 1) c(accu[valid], NA, NA)
    else c(NA, NA, NA),
    accuracy = accu,
    cv.models = cv.list
  )
  names(out$tot.accuracy.summary) <- c("mean", "sd", "sem")
  class(out) <- "rbiosvm_cv"
  return(out)
}

# load_dat_process_config: read the data processing config RData produced by the
# input-processing step and return the minmax / zscore flags as logicals.
# Falls back to list(minmax = FALSE, zscore = FALSE) if the file is missing.
load_dat_process_config <- function(out_dir, file_no_ext) {
  path <- paste0(out_dir, "/", file_no_ext, "_data_processing_config.RData")
  minmax <- FALSE
  zscore <- FALSE
  if (file.exists(path)) {
    suppressMessages(try(load(file = path), silent = TRUE))
    if (exists("DAT_PROCESS_CONFIG")) {
      minmax <- isTRUE(DAT_PROCESS_CONFIG$MINMAX_NORM)
      zscore <- isTRUE(DAT_PROCESS_CONFIG$ZSCORE_STAND)
    }
  }
  return(list(minmax = minmax, zscore = zscore))
}
