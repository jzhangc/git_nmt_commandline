# make_canaries_conn.R — generates leakage canary datasets for the
# connectivity_ml.sh audit (3D .mat input path).
#
# Structure (mirrors make_canaries.R for the 2D pipeline):
#   40 subjects x 4 slices (sessions) each = 160 .mat slices. Each slice is a
#   16 x 16 symmetric node-pair matrix; the upper triangle (120 edges) becomes
#   the feature row in _2D.csv. The annotation has 160 rows with sampleid
#   repeating 4 times per subject, so a row-level (non-group-aware) split or CV
#   fold can place slices of the same subject on both sides.
#   The subject-level label is assigned RANDOMLY (20 HC / 20 TC), so the label
#   is independent of the subject index and of any subject fingerprint.
#
# Edge layout (upper-triangle order, 120 edges for 16 nodes):
#   canary_conn_group.mat    (group-awareness canary, run with -x, FS on):
#     edges  1:16  F_fp01..F_fp16 — random binary (0/1) code per subject,
#                  constant within subject. Carries NO label information at
#                  the subject (group) level, but is a near-PERFECT label
#                  predictor at the row level whenever slices of the same
#                  subject end up on both sides of a fold. Binary codes do
#                  NOT interpolate under an RBF kernel after min-max scaling,
#                  so a group-aware pipeline scores only the honest signal
#                  level (~0.65-0.72, set by F_sig), while a row-level
#                  leaking pipeline scores >0.9.
#     edge   17    F_sig — weak genuine label signal (means +/-0.25, sd 1, d=0.5)
#     edges 18:120 pure noise
#
#   canary_conn_transform.mat  (transform-fit canary, run with -l):
#     same as group canary plus:
#     edge   18    F_out — bulk in (0.05, 0.95), with 10 planted lows
#                  (0.001..0.010) and 10 planted highs (0.991..0.999) on one
#                  slice of 20 distinct subjects. verify_transform_fit.R
#                  recovers the training rows from the saved svm_training and
#                  checks the persisted dat_transform_param against the
#                  training-only and whole-dataset fits.
#
#   canary_conn_reg_group.mat (regression group-awareness canary, run with
#     connectivity_ml_reg.sh; mirrors canary_reg_group.csv in make_canaries.R):
#     y is a continuous SUBJECT-level outcome in annot_conn_reg.csv: per-subject
#     random effect (sd 1) + within-slice noise (sd 0.25). Honest group-aware
#     final-CV RMSE ~ sqrt(1 + 0.25^2) ~ 1.03; a row-level (leaking) fold
#     assignment lets the model interpolate the 16-bit subject fingerprint ->
#     subject effect and collapses RMSE toward 0.25.
#     edges  1:16  same random binary subject fingerprint as the group canary
#     edge   17    F_sig — slice-level noise (no signal by design: the only
#                  subject-predictable structure is the fingerprint, which
#                  group-aware folds must not expose)
#     edges 18:120 slice-level noise (base random matrix)
#
#   canary_conn_uk.mat  (univariate prior-knowledge (-k) canary, run with -k -x):
#     edge    1    F_subj — exact subject INDEX (1..40), constant within
#                  subject. Labels are random per subject, so the index is
#                  uninformative at the group level: an in-fold screen should
#                  NOT select it. Under the pre-fix path (whole-dataset
#                  _w_prior.csv screen + row-level folds) it becomes a perfect
#                  subject lookup (AUC ~1.0).
#     edges  2:9   8 genuine signals (edge 2 d=0.5, edges 3:9 d=0.4)
#     edges 10:120 pure noise (111 features; total 120 >= ~60 so the in-fold
#                  univariate screen is statistically reliable, see R5 of the
#                  2D audit)
#
# All runs use the defaults minmax_norm=TRUE, log2_trans=FALSE (no log2
# guards needed). set.seed(20261130).
set.seed(20261130)
args <- commandArgs(FALSE)
out_dir <- file.path(dirname(sub("--file=", "", grep("--file=", args, value = TRUE)[1])), "canary_data")
dir.create(out_dir, showWarnings = FALSE)

require(R.matlab)

n_subj <- 40
slices_per_subj <- 4
n_nodes <- 16
n_edges <- n_nodes * (n_nodes - 1) / 2  # 120
n_slices <- n_subj * slices_per_subj    # 160

# random subject-level labels: 20 TC / 20 HC, assignment independent of subject index
subj_lab <- sample(c(rep(0, 20), rep(1, 20)))
lab_name <- ifelse(subj_lab == 0, "HC", "TC")
lab_sign <- 2 * subj_lab - 1  # +1 TC / -1 HC

# random 16-bit binary fingerprint per subject
fp <- matrix(sample(c(0, 1), n_subj * 16, replace = TRUE), ncol = 16)

# edge (row, col) map in the SAME upper-triangle order as input_dat_process.R
idx <- matrix(0, n_nodes, n_nodes)
ut <- upper.tri(idx)
ei <- row(idx)[ut]
ej <- col(idx)[ut]

build_mat <- function(edge_fn) {
  arr <- array(0, c(n_nodes, n_nodes, n_slices))
  for (s in seq_len(n_subj)) {
    for (r in seq_len(slices_per_subj)) {
      sl <- (s - 1) * slices_per_subj + r
      M <- matrix(rnorm(n_nodes * n_nodes), n_nodes, n_nodes)
      M <- edge_fn(M, s, r)  # edge_fn returns the modified matrix (R passes by value)
      M <- (M + t(M)) / 2  # symmetrize
      diag(M) <- 1
      arr[, , sl] <- M
    }
  }
  arr
}

# set both sides of edge k (2D indexing: row ei[k], col ej[k] and its mirror);
# returns the modified matrix (R passes by value)
set_edge <- function(M, k, v) {
  M[ei[k], ej[k]] <- v
  M[ej[k], ei[k]] <- v
  M
}

# 1. group-awareness canary (binary subject fingerprint on edges 1:16)
arr_g <- build_mat(function(M, s, r) {
  for (k in 1:16) M <- set_edge(M, k, fp[s, k])
  set_edge(M, 17, 0.25 * lab_sign[s] + rnorm(1))  # F_sig, d = 0.5
})
writeMat(file.path(out_dir, "canary_conn_group.mat"), sync = arr_g)

# 2. transform-fit canary (fingerprint + planted global min/max on edge 18)
f_out <- runif(n_slices, 0.05, 0.95)
one_slice_per_subj <- (seq_len(n_slices) - 1) %% slices_per_subj == 0
pick <- which(one_slice_per_subj)[sample(20)]
f_out[pick[1:10]] <- seq(0.001, 0.010, length.out = 10)   # 10 planted lows
f_out[pick[11:20]] <- seq(0.991, 0.999, length.out = 10)  # 10 planted highs
arr_t <- build_mat(function(M, s, r) {
  sl <- (s - 1) * slices_per_subj + r
  for (k in 1:16) M <- set_edge(M, k, fp[s, k])
  M <- set_edge(M, 17, 0.25 * lab_sign[s] + rnorm(1))  # F_sig, d = 0.5
  set_edge(M, 18, f_out[sl])                           # F_out
})
writeMat(file.path(out_dir, "canary_conn_transform.mat"), sync = arr_t)

# 3. univariate prior-knowledge canary (smooth subject-index fingerprint)
arr_u <- build_mat(function(M, s, r) {
  M <- set_edge(M, 1, s)                                       # F_subj = subject index
  M <- set_edge(M, 2, 0.25 * lab_sign[s] + rnorm(1))           # sig, d = 0.5
  for (k in 3:9) M <- set_edge(M, k, 0.20 * lab_sign[s] + rnorm(1))  # 7 sig, d = 0.4
  M
})
writeMat(file.path(out_dir, "canary_conn_uk.mat"), sync = arr_u)

# 4. regression group-awareness canary (subject-level continuous outcome;
#    see the header block for the design)
subj_effect_reg <- rnorm(n_subj)
arr_r <- build_mat(function(M, s, r) {
  for (k in 1:16) M <- set_edge(M, k, fp[s, k])
  set_edge(M, 17, rnorm(1))  # F_sig: slice-level noise (no subject signal)
})
writeMat(file.path(out_dir, "canary_conn_reg_group.mat"), sync = arr_r)

# regression annotation: 160 rows, sampleid repeats 4x per subject (slice order
# matches the mat), numeric y = subject effect + within-slice noise (sd 0.25)
annot_reg <- data.frame(
  sampleid = rep(seq_len(n_subj), each = slices_per_subj),
  score = subj_effect_reg[rep(seq_len(n_subj), each = slices_per_subj)] +
    rnorm(n_slices, sd = 0.25)
)
write.csv(annot_reg, file.path(out_dir, "annot_conn_reg.csv"), row.names = FALSE)

# annotation: 160 rows, sampleid repeats 4 times per subject (slice order matches)
annot <- data.frame(
  sampleid = rep(seq_len(n_subj), each = slices_per_subj),
  groupid = rep(lab_name, each = slices_per_subj)
)
write.csv(annot, file.path(out_dir, "annot_conn.csv"), row.names = FALSE)

# node file: IDs must be the 1-based matrix index strings (univariate.R string-matches them)
nodes <- data.frame(
  node_id = seq_len(n_nodes),
  region = paste0("R", (seq_len(n_nodes) - 1) %% 4 + 1)
)
write.csv(nodes, file.path(out_dir, "nodes_conn.csv"), row.names = FALSE)

cat("wrote canary_conn_group.mat, canary_conn_transform.mat, canary_conn_uk.mat,\n")
cat("canary_conn_reg_group.mat, annot_conn_reg.csv, annot_conn.csv, nodes_conn.csv in", out_dir, "\n")
cat("slices per class:", table(annot$groupid), "\n")
cat("reg annotation:", nrow(annot_reg), "rows,", length(unique(annot_reg$sampleid)), "subjects,\n")
cat("  y sd:", round(sd(annot_reg$score), 3), "(expected ~sqrt(1+0.25^2) ~ 1.03)\n")
