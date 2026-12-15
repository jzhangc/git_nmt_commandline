# Leakage & group-awareness audit of `connectivity_ml.sh` (classification, 3D .mat)

Date: 2026-11-30
Scope: `connectivity_ml.sh` pipeline (connectivity 3D `.mat` classification):
`input_dat_process.R` -> `univariate.R` -> `ml_svm.R` / `ml_svm_nofs.R` /
`cv_ml_svm.R` / `cv_ml_svm_nofs.R` -> `plsda_val_svm.R` / `cv_plsda_val_svm.R`.
Follow-up to the 2D audit (`docs/sessions/session-20261128-leakage_group_awareness.md`,
commit "0.5.x-20261129: leakage proof for train_class"): verify whether the
shared, already-fixed ML R files plus the conn-specific surfaces (shell `-k`
branch, `.mat` input processor, `log2_trans` path) are leakage-proof and
group-aware, fix what is not, and verify with deterministic `.mat` canaries.

## Summary of verdict

The conn classification SVM path (nested CV, final CV, final model,
prediction) is now **leakage-proof and group-aware**. The single
conn-specific leak (F1: `-k` feeding the whole-dataset `_w_prior.csv`
pre-filter with in-fold screening off) was fixed, and the fix was then
superseded/absorbed by the same day's `-k` deprecation refactor (`-k` =
alias of `-u` in all four pipelines, ML input unconditionally the raw
`_2D.csv`). Verified with deterministic 3D `.mat` canaries: the
group-fingerprint canary scores nested CV AUC **0.658** / final CV
**0.695** (honest signal level; a row-level-leaking nested CV scores ~1.0
on this canary shape); the persisted `dat_transform_param` is byte-exact
against the training-only fit (regular mode) and the whole-dataset fit
(cv-only mode); the `-k`/`-u` canary completes with honest AUC and the
subject-index edge is NOT selected by the in-fold screen. One package-side
residual remains in the CV-only PLS-DA validation (F2, documented).

## Data flow (how transforms are applied, post-fix)

1. `input_dat_process.R` reads the first variable of the `.mat`
   (`n_nodes x n_nodes x n_samples`, upper triangle -> one feature row per
   sample, pair names `i_j`), joins the annotation row-by-row
   (annotation rows must equal dim 3), and writes a **raw**
   `<base>_2D.csv` (columns `sampleid, y, <edges...>`, rows sorted by
   contrast-group order) plus a flag-only `<base>_data_processing_config.RData`
   (`MINMAX_NORM` / `ZSCORE_STAND` / contrast / var names). **No transform is
   applied here** (explicit note at `input_dat_process.R:97-100`).
2. `univariate.R` runs whole-dataset univariate analysis (limma) on the raw
   `_2D.csv` for plots/tables and writes `_w_prior.csv`. Since this audit, the
   ML step **no longer consumes `_w_prior.csv`** in `-k` mode (see F1);
   `univariate.R` keeps running for its plots/tables.
3. ML step (`ml_svm*` regular / `cv_ml_svm*` cv-only), shared with the 2D
   pipeline and already fixed in the 2D audit:
   - **Regular mode** (`ml_svm.R`): group-aware train/test split (all rows of a
     repeated `sampleid` stay on one side; `ml_svm.R:148-167`), then
     `transform_train_test()` fits min-max / z-score on the **training rows
     only** and applies the fitted parameters to train + test
     (`ml_svm.R:175-179`); `dat_transform_param` is persisted in the model
     RData. Nested CV runs on the transformed training set via
     `rbioClass_svm_ncv_fs_v3` with `sampleIds` (group-aware outer folds) and
     `univariate.fs = CVUNI` (in-fold univariate screen when `-k`/`-u`);
     `log2_trans` enters only as `uni.log2trans`, i.e. per-fold `log2(x+2)`
     **inside** the screen, never on the whole dataset. The final-CV estimate
     `svm_m_cv` is `group_aware_svm_cv()` on the **raw** training copy
     (`ml_svm.R:321-322`): per-fold transform fit on each fold's training rows.
   - **CV-only mode** (`cv_ml_svm.R`): the nested CV receives the **raw** data
     with `sampleIds` and `center.scale = minmax || zscore`, so the transform
     is fit **per outer fold** on the fold's training rows only
     (`cv_ml_svm.R:159-168`). The final model is fit on the whole dataset
     (all data = its training set), so a whole-dataset transform is applied
     right before fitting (`cv_ml_svm.R:244-253`); the persisted
     `dat_transform_param` (whole-set fit) is what prediction applies to new
     data. The final-CV estimate uses `group_aware_svm_cv()` on the raw copy
     (`cv_ml_svm.R:281-282`).
   - **Prediction** (`pred_dat_process*`): loads the model RData and applies
     the persisted `dat_transform_param` to the new batch (no re-fit).
4. `merge_rdata` (`connectivity_ml.sh:272`) merges only the flag-only
   `DAT_PROCESS_CONFIG` into the model RData (name-collision skip); no data
   objects, no leak.

## Findings (pre-fix)

### F1. HIGH: conn `-k` mode fed the whole-dataset univariate pre-filter into ML
`connectivity_ml.sh:150-154` selected the ML input by KFLAG: with `-k`
(KFLAG=0, prior ON) it fed `_w_prior.csv` -- the univariate screen run on the
**whole dataset** (including test-set labels: `univariate.R:210` design on all
samples, `:225-239` whole-dataset limma DE, `:314-335` selection by
whole-dataset p-values, `:371,376` export) -- to the ML step, while `CVUNI`
stayed FALSE (default `scripts/sys_init_class_conn.sh:26`; the `-k` branch at
`:184-186` never set it). Feature selection therefore used test information,
and no in-fold screening compensated. This is exactly the 2D finding F3 that
the 2026-11-28 audit fixed in `train_class.sh` (`:121-130`) but never
propagated to the conn script.

### F1b. HIGH (compounds F1): `_w_prior.csv` values are whole-dataset transformed
When `log2_trans=TRUE`, `univariate.R:114-117` applies per-feature `log2`
with the **whole-dataset** feature minimum and `:142-143` quantile-normalizes
across **all samples**; the exported matrix (`:371`) carries those
whole-dataset values into ML under `-k`. Fixed together with F1: the ML step
no longer consumes `_w_prior.csv` at all.

### F2. MEDIUM (package-side residual, documented): CV-only PLS-DA validation on whole-dataset z-scored data
`cv_plsda_val_svm.R:110-121` passes `svm_m$inputX` through
`center_scale(...)$centerX` (RBioFS: z-score, mean **and** SD) before
`rbioClass_plsda`. In CV-only mode `svm_m$inputX` is the whole dataset, so the
PLS-DA validation CV (ncomp selection) is estimated on data standardized with
full-set statistics. Note: AGENTS.md describes this residual as "a small
mean-only leak"; it is actually a full z-score. Scope is limited to the
PLS-DA validation numbers (a secondary evaluation of the SVM); the SVM model,
nested CV, final CV, and prediction path are untouched. Not fixable in the
repo without patching RBioFS (`rbioClass_plsda` centers internally,
unconditionally).

### F3. LOW (no ML impact): whole-dataset descriptive statistics in `univariate.R`
All-features hclust + PCA (`univariate.R:154-204`) and sig PCA
(`:342-359`) run on the whole-dataset matrix. Exploratory plots only; nothing
downstream of them feeds the ML step. Left as-is.

## Verified clean (no change needed)

- `input_dat_process.R`: raw `_2D.csv` + flag-only config
  (`:97-100` note, `:118-119` exports) -- matches the fixed `_2d` variant.
- `ml_svm.R` / `ml_svm_nofs.R` / `cv_ml_svm.R` / `cv_ml_svm_nofs.R`: all carry
  the 2D-audit fixes (raw copies `training_raw` / `ml_dfm_raw`,
  `transform_train_test`, `rbioClass_svm_ncv_fs_v3` + `sampleIds` +
  `univariate.fs = CVUNI` + per-fold `center.scale`, `group_aware_svm_cv` for
  `svm_m_cv`, `dat_transform_param` persisted, fs-failure check before
  extraction, `conflict_ids` defined).
- RBioFS in-fold univariate screen (verified in the installed
  0.8.3.20261126 source): per-fold `log2(x+2)`, per-fold quantile preproc,
  per-fold limma, per-fold transform -- all leak-free; engages when
  `univariate.fs` is TRUE.
- `merge_rdata` at `connectivity_ml.sh:272`: flag-only objects merged.
- No other pre-split whole-dataset statistics anywhere in the conn chain
  (swept `scale(`, `colMeans`, `rowMeans`, `colSds`, `quantile(`, `aggregate(`).

## Fixes

| File | Change |
|---|---|
| `connectivity_ml.sh` | `-k` branch now feeds the full `_2D.csv` with `CVUNI=TRUE`: univariate screening runs **inside each nested CV fold** (RBioFS `univariate.fs`), leakage-proof, equivalent to `-u`. Display text updated to "ON (in-fold, leakage-proof)" / `_2D.csv`. |
| `src/help_var_class_conn` | `-k` help text updated to state the leak-free in-fold behavior (mirrors `src/help_var_class_2d`). |

`dat_transform_param` semantics unchanged: regular mode = training-only fit;
CV-only mode = whole-dataset fit. No R files changed in this session.

**Follow-up refactor (same day, repo owner, supersedes the branch fix):**
`-k` became a **deprecated alias of `-u`** in all four training pipelines
(classification + regression, 2D + conn): `KFLAG` removed, `-k` prints a
deprecation WARNING and sets `UFLAG=0` / `CVUNI=TRUE`, and the ML input is
now unconditionally the raw `_2D.csv` (no KFLAG branch at all). The leakage
fix is preserved: univariate screening runs in-fold on raw data in every
pipeline. AGENTS.md flag-conventions section updated accordingly.

## Evidence (canary suite)

Canaries: `data/leakage_canary/make_canaries_conn.R` (`set.seed(20261130)`),
3D `.mat` format mirroring `make_canaries.R`: 40 subjects x 4 slices
(sessions) each = 160 slices of a 16x16 symmetric node-pair matrix
(120 edges = features); annotation has 160 rows with `sampleid` repeating 4
times per subject (so a row-level split/fold can place slices of one subject
on both sides); subject-level labels assigned **randomly** (20 TC / 20 HC),
independent of subject index and fingerprint.

- `canary_conn_group.mat`: 16 binary subject-fingerprint bits on edges
  1:16 (perfect subject IDs, no group-level label info) + F_sig edge
  (d = 0.5) + 103 noise edges.
- `canary_conn_transform.mat`: same + F_out edge with 20 planted global
  extremes (10 lows 0.001..0.010, 10 highs 0.991..0.999) for the
  transform-fit discrimination.
- `canary_conn_uk.mat`: F_subj edge = subject index (1..40) + 8 signal edges
  (d = 0.5, then 0.4) + 111 noise edges (120 total >= ~60 so the in-fold
  univariate screen is reliable; see R5 of the 2D audit).

### Results

| Run | Pipeline state | Metric | Value |
|---|---|---|---|
| G1: `cv_ml_svm.R` (fixed), `canary_conn_group.mat`, `-x` | post-fix | nested CV AUC | **0.658** (honest; the pre-fix row-level path scores ~1.0 on this canary shape -- 1.000 measured on the 2D analogue) |
| G1: same, final CV (group-aware) | post-fix | final CV AUC | **0.695** |
| T1: `canary_conn_transform.mat`, regular `-l`, `verify_transform_fit.R` | post-fix | persisted `dat_transform_param` | **PASS = TRAINING-ONLY fit** (all 120 features; F_out edge obs fmin 0.001 / fmax 0.999 match the recovered training statistics) |
| T2: `canary_conn_transform.mat`, cv-only `-l`, `verify_transform_fit.R` | post-fix | persisted `dat_transform_param` | **PASS = WHOLE-DATASET fit** (correct in CV-only mode: final model trains on all data; 160/160 rows recovered, all 120 features). Final CV AUC 0.742 (honest) |
| U1: `canary_conn_uk.mat`, `-k -x` (`config_uk`) | post-fix | nested CV AUC / selected features | nested CV AUC **0.581** (honest, NOT ~1.0), final CV 0.711; selected features `1_3 3_11 2_4 8_15` -- **F_subj edge `1_2` NOT selected** (in-fold screen correctly sees the subject index as uninformative); deprecation WARNING printed (2 lines) |

Run notes: (a) T1's shell run exited 2 because the repo files were rewritten
by a concurrent edit (the `-k` deprecation refactor) mid-run, so bash hit a
parse error *after* the ML step completed; the SVM model RData was saved and
the transform verification is valid. (b) Runtimes: G1 58m, T1 (nofs) died
post-ML (see a), T2 (nofs) 8h23m, U1 6m. The nofs canaries are slow because
the nofs scripts compute kernel SHAP on all 120 features before saving the
model RData (no SHAP toggle in config); the FS runs (G1, U1) are fast because
SFS first reduces the feature set. (c) U1's nested CV AUC (0.581) is lower
than the 2D U1 analogue (0.898) because SFS with `fs_count_cutoff=5` kept
only 4 features here (2 of the 8 planted signals + 2 noise) out of the 120
edges (111 noise): with a single weak-signal pair the honest AUC floor is
~0.58-0.65. The anti-leak acceptance criteria all hold: run completes, AUC
nowhere near 1.0, and the perfect subject lookup (`1_2`) is not selected.

## Residuals and out-of-scope items

- **R1 (package-side, CV-only PLS-DA validation):** see F2 above. The SVM
  path (nested CV, final CV, final model, prediction) is fully
  leakage-proof and group-aware.
- **R2 (behavior note):** the in-fold univariate screen (RBioFS
  `uni_PreProc`, quantile normalization + limma) is statistically
  unreliable below ~30-60 features (2D audit R5); the conn canaries use
  120 edges. Real connectivity datasets (hundreds-thousands of edges) are
  unaffected.
- **R3 (pre-existing quirk, inherited from the 2D audit):** a *relative*
  `-o` dir breaks the ML steps; all documented canary commands use
  absolute, pre-created dirs.
- **R4 (out of scope):** `connectivity_ml_reg.sh` (regression) and the
  `reg_*` R scripts were not audited in this session.

## Deliverables added

- `data/leakage_canary/make_canaries_conn.R` - conn canary generator
  (seed 20261130): 3 `.mat` files + `annot_conn.csv` + `nodes_conn.csv`.
- `data/leakage_canary/run_canaries_conn.sh` - one-command conn canary suite
  (G1, T1, T2, U1 + transform verification + AUC/feature summary).
- Reuses `data/leakage_canary/verify_transform_fit.R` (generic over the
  `_2D.csv` + model RData contract, so it works unchanged for conn).

## Reproduction

```bash
cd /Users/jingzhang/Documents/git_repo/git_nmt_commandline
T=/private/var/folders/h0/y9lck4c90jzgw8k3xs0h6zlc0000gn/T/opencode/leaktest_conn
bash data/leakage_canary/run_canaries_conn.sh $T
# or individually:
Rscript data/leakage_canary/make_canaries_conn.R
C=data/leakage_canary/canary_data
# G1: expect nested CV AUC ~0.6-0.75 (honest), NOT ~1.0
mkdir -p $T/g1
bash connectivity_ml.sh -i $C/canary_conn_group.mat \
  -a $C/annot_conn.csv -s sampleid -g groupid \
  -n $C/nodes_conn.csv -d node_id -r region -c "TC-HC" -x -o $T/g1
# T1/T2: expect PASS (training-only / whole-dataset fit respectively)
mkdir -p $T/t1 $T/t2
bash connectivity_ml.sh -i $C/canary_conn_transform.mat \
  -a $C/annot_conn.csv -s sampleid -g groupid \
  -n $C/nodes_conn.csv -d node_id -r region -c "TC-HC" -l -o $T/t1
bash connectivity_ml.sh -i $C/canary_conn_transform.mat \
  -a $C/annot_conn.csv -s sampleid -g groupid \
  -n $C/nodes_conn.csv -d node_id -r region -c "TC-HC" -l -x -o $T/t2
Rscript data/leakage_canary/verify_transform_fit.R $T/t1/OUTPUT canary_conn_transform regular
Rscript data/leakage_canary/verify_transform_fit.R $T/t2/OUTPUT canary_conn_transform cvonly
# U1: expect honest AUC (~0.8-0.9), and edge 1_2 (F_subj) NOT selected
mkdir -p $T/u1
bash connectivity_ml.sh -i $C/canary_conn_uk.mat \
  -a $C/annot_conn.csv -s sampleid -g groupid \
  -n $C/nodes_conn.csv -d node_id -r region -c "TC-HC" -k -x \
  -m $C/config_uk -o $T/u1
```
