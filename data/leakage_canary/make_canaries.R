# make_canaries.R — generates leakage canary datasets for the train_class.sh audit.
#
# Common structure: 40 subjects x 4 rows (sessions) each = 160 rows. The
# subject-level label is assigned RANDOMLY (20 HC / 20 TC), so the label is
# independent of the subject index and of any subject fingerprint.
#
# Canary 1 (canary_group.csv): group-awareness canary.
#   - F_fp01..F_fp16: random binary (0/1) code per subject, constant within
#     subject. It carries NO label information at the subject (group) level,
#     but is a near-PERFECT label predictor at the row level whenever rows of
#     the same subject end up on both sides of a split/CV fold (the model
#     memorizes subject code -> label). Binary codes do NOT interpolate under
#     an RBF kernel after min-max scaling (a test subject's code differs from
#     every training subject's code in ~half the bits), so a correctly
#     group-aware pipeline scores only the honest signal level (~0.65-0.72,
#     set by F_sig), while a row-level-leaking pipeline scores >0.9.
#   - F_sig:  weak genuine label signal (means +/-0.25, sd 1).
#   - F_noise: pure noise.
#
# Canary 2 (canary_transform.csv): transform-fit canary (used with -l nofs).
#   - Same subject structure plus:
#   - F_out: single row at exactly 0 and single row at exactly 1 (the global
#     min/max), all other rows in (0.05, 0.95). verify_transform_fit.R recovers
#     the training rows from the saved ml_training.csv and checks the persisted
#     dat_transform_param against the training-only and whole-dataset fits.
#
# Canary 3 (canary_uk.csv): univariate prior-knowledge (-k) canary.
#   - F_sig + F_sig2..F_sig8: genuine row-level signal (d = 0.5, then 0.4).
#     PLUS 50 pure-noise features (F_nz01..F_nz50). Total feature count
#     matters: the in-fold univariate screen (RBioFS uni_PreProc) applies
#     sample-column QUANTILE normalization, which with only ~10 features
#     destroys the data (every sample column becomes the same ~10 rank
#     values) and scrambles the limma t-statistics (measured: with 10
#     features, F_noise beats all 8 true signals). With ~60 features the
#     screen reliably recovers 7-8 of the 8 signals in every fold, so the
#     nested rRF-FS can run.
#   - F_subj: exact subject INDEX (smooth numeric), constant within subject.
#     Labels are assigned randomly per subject, so the index is uninformative
#     at the group level: an in-fold screen should NOT select it. If a
#     pipeline ever lets it through a whole-dataset screen into row-level
#     folds, it becomes a perfect subject lookup (AUC ~1.0).
#   - New -k (in-fold univariate on the full _2D.csv, group-aware nested CV):
#     honest AUC ~0.75-0.9 from the eight genuine signals; never ~1.0, and
#     never driven by F_subj.
set.seed(20261126)
args <- commandArgs(FALSE)
out_dir <- file.path(dirname(sub("--file=", "", grep("--file=", args, value = TRUE)[1])), "canary_data")
dir.create(out_dir, showWarnings = FALSE)

n_subj <- 40
rows_per_subj <- 4
# random subject-level labels: 20 TC (1) / 20 HC (0), assignment independent of subject index
subj_lab <- sample(c(rep(0, 20), rep(1, 20)))
# random 16-bit binary fingerprint per subject
fp <- matrix(sample(c(0, 1), n_subj * 16, replace = TRUE), ncol = 16)
colnames(fp) <- paste0("F_fp", sprintf("%02d", 1:16))

base <- function(fp_matrix, extra = list()) {
  do.call(rbind, lapply(seq_len(n_subj), function(i) {
    d <- data.frame(
      subjectid = sprintf("sub%02d", i),
      groupid = ifelse(subj_lab[i] == 0, "HC", "TC"),
      F_sig = 0.25 * (2 * subj_lab[i] - 1) + rnorm(rows_per_subj),
      F_noise = rnorm(rows_per_subj)
    )
    for (j in seq_len(ncol(fp_matrix))) d[[colnames(fp_matrix)[j]]] <- fp_matrix[i, j]
    for (nm in names(extra)) d[[nm]] <- extra[[nm]][i]
    d
  }))
}

# 1. group-awareness canary (binary fingerprint)
canary1 <- base(fp)
write.csv(canary1, file.path(out_dir, "canary_group.csv"), row.names = FALSE)

# 2. transform-fit canary (binary fingerprint + planted global min/max)
# 10 planted lows (0.001..0.010) and 10 planted highs (0.991..0.999) on rows of
# 20 distinct subjects; the bulk is (0.05, 0.95). If the min-max transform is
# fit on the training set only, at least one planted extreme will (with prob
# > 0.988) fall in the test set and the persisted fmin/fmax will differ from
# the whole-dataset values.
ct <- base(fp)
ct$F_out <- runif(nrow(ct), 0.05, 0.95)
one_row_per_subj <- which(!duplicated(ct$subjectid))
pick <- sample(one_row_per_subj, 20)
low_rows <- pick[1:10]; high_rows <- pick[11:20]
ct$F_out[low_rows] <- seq(0.001, 0.010, length.out = 10)
ct$F_out[high_rows] <- seq(0.991, 0.999, length.out = 10)
write.csv(ct, file.path(out_dir, "canary_transform.csv"), row.names = FALSE)

# 3. univariate prior-knowledge canary (smooth subject-index fingerprint)
canary3 <- base(matrix(0, n_subj, 0), list(F_subj = seq_len(n_subj)))
lab3 <- ifelse(canary3$groupid == "TC", 1, -1)
for (k in 2:8) canary3[[paste0("F_sig", k)]] <- 0.40 * lab3 + rnorm(nrow(canary3))
nz <- matrix(rnorm(nrow(canary3) * 50), ncol = 50)
colnames(nz) <- paste0("F_nz", sprintf("%02d", 1:50))
canary3 <- cbind(canary3, nz)
write.csv(canary3, file.path(out_dir, "canary_uk.csv"), row.names = FALSE)

# 4. regression group-awareness canary (canary_reg_group.csv)
# y is a continuous outcome that lives at the SUBJECT level: a per-subject
# random effect (sd 1) plus small within-subject noise (sd 0.25). The
# 16-bit fingerprint is a perfect subject identifier, so any row-level CV
# fold (rows of the same subject on both sides) lets the model interpolate
# fingerprint -> subject effect and collapse RMSE to the within-subject
# noise level (~0.25); a group-aware fold (whole subjects held out) must
# score the honest level ~ sqrt(1 + 0.25^2) ~ 1.03. 66 total features
# (16 fp + F_sig + F_noise + 48 noise) keep the in-fold univariate screen
# (quantile normalization) statistically reliable (see canary_uk notes).
subj_effect <- rnorm(n_subj)
canary4 <- do.call(rbind, lapply(seq_len(n_subj), function(i) {
  d <- data.frame(
    subjectid = sprintf("sub%02d", i),
    score = subj_effect[i] + rnorm(rows_per_subj, sd = 0.25),
    F_sig = rnorm(rows_per_subj),
    F_noise = rnorm(rows_per_subj)
  )
  for (j in seq_len(ncol(fp))) d[[colnames(fp)[j]]] <- fp[i, j]
  d
}))
nz4 <- matrix(rnorm(nrow(canary4) * 48), ncol = 48)
colnames(nz4) <- paste0("F_nz", sprintf("%02d", 1:48))
canary4 <- cbind(canary4, nz4)
write.csv(canary4, file.path(out_dir, "canary_reg_group.csv"), row.names = FALSE)

cat("wrote canary_group.csv, canary_transform.csv, canary_uk.csv, canary_reg_group.csv in", out_dir, "\n")
cat("subjects per class:", table(canary1$groupid), "\n")

# ============================================================================
# Phase 2 silent-correctness canaries (GC entries; plan:
# docs/sessions/session-20261217-phase2_silent_correctness_fix_plan.md §5).
# Generated in a SEPARATE seed block appended below so re-running this script
# leaves canary_group/transform/uk/reg_group byte-identical.
# ============================================================================
set.seed(20261217)

# 5. GC2 RNG-stream reservation (SUPERSEDED DATA, D-9 repair 2026-12-17).
#    The original 5-feature canary_gc2.csv (F_c1..F_c3 signal + F_n1/F_n2
#    noise, rnorm-based) was defective: the package's in-fold univariate
#    screen quantile-normalizes (uni_PreProc, normMethod="quantile") before
#    limma, and quantile normalization on only 5 probes rank-collapses every
#    sample onto the same 5-value distribution, destroying the planted d~1.0
#    signal (~30% of 3-fold splits found ZERO significant features at
#    uni_alpha=0.05; on_fold_error=abort made GC2 red regardless of M-F2).
#    The draws below are RETAINED UNCHANGED so the RNG stream reaching blocks
#    6-7 (canary_gc3.csv / canary_gc7.csv, whose red baselines were recorded
#    against the current CSVs) stays byte-identical. The replacement
#    canary_gc2.csv (60 count-like features) is generated at the END of this
#    script (block 8) under its own dedicated seed and overwrites nothing
#    else; do not write canary_gc2.csv here.
n_gc2 <- 40
lab_gc2 <- sample(c(rep("HC", 20), rep("TC", 20)))
canary5 <- data.frame(
  subjectid = sprintf("gc2sub%02d", seq_len(n_gc2)),
  groupid = lab_gc2
)
sig_gc2 <- 0.5 * (2 * as.integer(canary5$groupid == "TC") - 1) # +/-0.5 -> d = 1.0
for (j in 1:3) canary5[[paste0("F_c", j)]] <- 3 + sig_gc2 + rnorm(n_gc2, sd = 1)
for (j in 1:2) canary5[[paste0("F_n", j)]] <- 3 + rnorm(n_gc2, sd = 1)

# 6. GC3 (canary_gc3.csv): per-class AUC labeling canary (M-F3 / B-N6).
#    Unbalanced 3-class set, repeated sampleids (x2 rows per subject):
#    class A = 4 subjects (8 rows) PERFECTLY separable from B/C by F_s1/F_s2
#    (A at ~3, B/C at ~0, row noise sd 0.2); classes B (6 subjects / 12 rows)
#    and C (5 subjects / 10 rows) are pure noise (indistinguishable).
#    With contrast "A-B" the input-processing step sorts rows A, B, C, so
#    levels(y) = A, B, C. With svm_cross_k = 8 the group-aware CV folds put
#    the 4 A subjects in 4 distinct folds (rep_len assigns distinct folds
#    first), so >= 2 TEST folds contain no class-A row: the package builds
#    those folds' svm.roc_object over droplevels()-reduced levels (B, C
#    first), and the pre-fix POSITIONAL extractor (roc_object[[i]], i =
#    position in the full A,B,C order) lands the ~1.0 AUC under the wrong
#    class label and records NA/out-of-bounds for the missing tail class.
#    A name-based extractor is label-correct by construction.
subj_cls <- c(rep("A", 4), rep("B", 6), rep("C", 5))
canary6 <- do.call(rbind, lapply(seq_along(subj_cls), function(i) {
  cls <- subj_cls[i]
  s1 <- if (cls == "A") 3 + rnorm(2, sd = 0.2) else rnorm(2)
  s2 <- if (cls == "A") 3 + rnorm(2, sd = 0.2) else rnorm(2)
  data.frame(
    subjectid = sprintf("gc3sub%02d", i),
    groupid = rep(cls, 2),
    F_s1 = s1,
    F_s2 = s2,
    F_n1 = rnorm(2), F_n2 = rnorm(2), F_n3 = rnorm(2), F_n4 = rnorm(2)
  )
}))
write.csv(canary6, file.path(out_dir, "canary_gc3.csv"), row.names = FALSE)

# 7. GC7 (canary_gc7.csv): conflicting-label repeated-sampleid canary
#    (S-M9 / N-P2-1). sub01 carries TWO rows with DIFFERENT class labels
#    (HC + TC); the other 10 subjects are label-consistent (5 HC / 5 TC).
#    The ML scripts detect the conflict and emit the conflicting_sampleid
#    sentinel; the pre-fix shell only checks that sentinel in FS mode
#    (LFLAG guard), so a -l (nofs) run dies generically instead of with the
#    actionable conflicting-sampleid banner. 2 features suffice (the check
#    runs before any modelling).
conf_rows <- rbind(
  data.frame(subjectid = "gc7sub01", groupid = "HC"),
  data.frame(subjectid = "gc7sub01", groupid = "TC"), # the conflict
  data.frame(subjectid = sprintf("gc7sub%02d", 2:11), groupid = rep(c("HC", "TC"), 5))
)
canary7 <- conf_rows
canary7$F_sig <- 2 + rnorm(nrow(canary7), sd = 0.5)
canary7$F_n <- rnorm(nrow(canary7))
write.csv(canary7, file.path(out_dir, "canary_gc7.csv"), row.names = FALSE)

# 8. GC2 v2 (canary_gc2.csv, D-9 repair 2026-12-17): regular-mode nested-CV
#    transform-contract canary (M-F2), 60 count-like features (U1-style probe
#    count so the package's in-fold quantile normalization preserves signal;
#    the 5-probe original collapsed it — see block 5). Design: 40 rows,
#    unique sampleids (group-awareness is NOT the variable under test),
#    3 signal features F_s1..F_s3 = rpois(4) + 2*I(TC) (mean diff 2, within-
#    group sd 2 -> d ~ 1.0, honest level; expected nested AUC ~0.8-0.9, below
#    the GC2 assertion's 0.95 ceiling) and 57 pure-noise rpois(5) features.
#    All values are non-negative integers, so the raw min > -2 log2(x+2) gate
#    passes on raw data (post-fix), while the pre-fix z-scored input
#    (minmax_norm=FALSE + zscore_standardization=TRUE) pushes the many exact
#    zeros of Poisson draws to z ~ -2.2, tripping the non-finite gate ->
#    fs_failure. Dedicated seed block so the 20261217 stream (blocks 5-7) is
#    untouched.
set.seed(20261218)
n_gc2v2 <- 40
lab_gc2v2 <- sample(c(rep("HC", 20), rep("TC", 20)))
canary5v2 <- data.frame(
  subjectid = sprintf("gc2sub%02d", seq_len(n_gc2v2)),
  groupid = lab_gc2v2
)
tc_shift <- 2 * as.integer(canary5v2$groupid == "TC") # 0 (HC) / 2 (TC)
for (j in 1:3) canary5v2[[paste0("F_s", j)]] <- rpois(n_gc2v2, 4) + tc_shift
for (j in 1:57) canary5v2[[sprintf("F_n%02d", j)]] <- rpois(n_gc2v2, 5)
write.csv(canary5v2, file.path(out_dir, "canary_gc2.csv"), row.names = FALSE)

# 9. GC3 v2 (canary_gc3.csv, D-12 repair 2026-12-17): same design as block 6
#    (unbalanced 3-class, x2 rows per subject, class A = 4 subjects perfectly
#    separable by F_s1/F_s2, B/C pure noise) with the group count raised from
#    15 to 30 (60 rows). Why: with 15 sampleid groups and svm_cross_k = 8, the
#    e1071mc group-aware internal CV (activated for the final-model fit by
#    batch 2a's sampleIds + D8 n_cores force) leaves an EMPTY test fold in
#    ~35% of draws (0/500 at <= 6 folds); one.fold then calls predict.svm on
#    0 rows and hard-errors ("'names' attribute [2] must be the same length as
#    the vector [0]"), which under mclapply corrupts the result into
#    "r$acc: $ operator is invalid for atomic vectors" and kills the run before
#    save(). At 30 groups the rep_len fold structure covers every fold (0/1000
#    empty at k = 8/7/6), while the red mechanism is preserved STRUCTURALLY:
#    4 A subjects land in 4 distinct test folds (rep_len), so >= 4 TEST folds
#    contain no class-A row, the package builds those folds' svm.roc_object
#    over reduced levels (B, C), and the pre-fix POSITIONAL extractor puts a
#    noise-class AUC under class A's label (A mean < 0.95 -> assertion fails).
#    Note: the original Step-0 red failure mode (class C mean = NA, no na.rm)
#    is neutralized by batch 2d's na.rm = TRUE, so the re-recorded red relies
#    on the positional-scramble failure mode instead. Dedicated seed block;
#    blocks 5-8 draws are untouched so every other CSV regenerates
#    byte-identically (block 6's canary6 write is superseded here, same
#    pattern as the D-9 gc2 repair).
set.seed(20261219)
subj_cls <- c(rep("A", 4), rep("B", 13), rep("C", 13))
canary6v2 <- do.call(rbind, lapply(seq_along(subj_cls), function(i) {
  cls <- subj_cls[i]
  s1 <- if (cls == "A") 3 + rnorm(2, sd = 0.2) else rnorm(2)
  s2 <- if (cls == "A") 3 + rnorm(2, sd = 0.2) else rnorm(2)
  data.frame(
    subjectid = sprintf("gc3sub%02d", i),
    groupid = rep(cls, 2),
    F_s1 = s1,
    F_s2 = s2,
    F_n1 = rnorm(2), F_n2 = rnorm(2), F_n3 = rnorm(2), F_n4 = rnorm(2)
  )
}))
write.csv(canary6v2, file.path(out_dir, "canary_gc3.csv"), row.names = FALSE)

cat("wrote canary_gc2.csv, canary_gc3.csv, canary_gc7.csv in", out_dir, "\n")
cat("gc2 per class:", table(canary5v2$groupid),
    "| gc3 per class:", table(canary6v2$groupid), "subjects:", length(unique(canary6v2$subjectid)),
    "| gc7 rows:", nrow(canary7), "\n")
