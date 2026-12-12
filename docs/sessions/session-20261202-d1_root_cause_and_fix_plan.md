# D1 root cause and fix plan: conn CV-only in-fold univariate (fs_failure)

Date: 2026-12-02
Scope: RBioFS package (`~/Documents/git_repo/git_RBioFS`, v0.8.3-20261126) plus
this repo (`git_nmt_commandline`). Resolves residual D1 from
`docs/sessions/session-20261130-k_option_deprecation.md` (see its "D1 follow-up" section
for the full forensics; that section is the authoritative record).
Status: **resolved** (2026-12-05). Phase 1 (RBioFS 0.8.3-20261202) and Phase 2
(repo rollout) implemented; Phase 3 verification matrix green on all five runs
(3.1 D1 repro exit 0 with honest AUC, 3.2 full conn canary suite, 3.3 2D
classification canary, 3.4 regression base variant, 3.5 package suite 170/170)
— see `docs/sessions/session-20261205-phase3_verification_matrix.md`. Phases below are
self-contained prompts for execution, in order (kept as the record of what was
applied).

## Root cause (summary)

D1 was a misdiagnosis: there was no hard termination. The R5 run
(`connectivity_ml.sh -k -x`, `canary_conn_group.mat`) completed all 10 outer
folds and exited through the designed `fs_failure` path (exit 1, 1m44s). The
underlying trigger is a boundary bug in RBioFS's in-fold univariate screen: when
exactly one feature passes FDR, `pcutoff = max(FDR raw-Ps)` equals that
feature's own P and the strict `P.Value < pcutoff` selection excludes it, so the
fold stops with "No statistically significant features found" even though a
significant feature exists. On the weak-signal group canary, 5 of 10 folds land
on the edge. `foreach(..., .errorhandling = "stop") %do%` runs all folds before
reporting the first failure, and the last FS artifacts on disk are from fold 6,
which is why the incident read as "crashed mid nested CV after fold ~6/10".

Secondary defects fixed in the same pass:

- randomForest C-level `cptable` error at p=2 features (folds 1-2 in R5): caught
  by the per-fold tryCatch (fallback = all features) but should be guarded so
  the C-error path disappears.
- Deferred error propagation in the outer FS loop
  (`rbioClass_svm.R:785` base, `:1987` v3): a fold-k failure still runs folds
  k+1..10 first (wasted compute, confusing logs).
- The same pcutoff edge in `R_files/univariate*.R` (plots-only path).

Out of scope: the `CVUNI=FALSE` baseline slowness (>15 min on the 120-feature
canary; nofs conn canary 8h23m) is a separate pre-existing performance issue
(`nTimes = 50` x `ntree = 501` SFS over the full feature set). Track separately.

---

## Phase 1 prompt: RBioFS package fixes

Work in `~/Documents/git_repo/git_RBioFS` (package root: `RBioFS/`). The
installed copy lives in the system library
(`/Library/Frameworks/R.framework/Versions/4.6/Resources/library/RBioFS`), which
is group-writable by `admin` (no sudo needed). Commit each step separately with
a message citing D1 / pcutoff edge.

### 1.1 pcutoff boundary fix (the D1 fix)

File `RBioFS/R/rbioClass_svm.R`, three lines (one per active variant):

- line 663  -> `rbioClass_svm_ncv_fs` (base; used by the regression pipelines
  `reg_ml_svm.R` / `cv_reg_ml_svm.R`)
- line 1270 -> `rbioClass_svm_ncv_fs_v2`
- line 1868 -> `rbioClass_svm_ncv_fs_v3` (used by the classification pipelines
  `ml_svm.R` / `cv_ml_svm.R`)

In each, change:

    uni_sig_fs <- as.character(cv_fit_dfm[which(cv_fit_dfm$P.Value < pcutoff), "feature"])

to:

    uni_sig_fs <- as.character(cv_fit_dfm[which(cv_fit_dfm$P.Value <= pcutoff), "feature"])

Do NOT touch `RBioFS/R/legacy.R:328` (`rbioClass_svm_ncv_fs_legacy`, unused by
this repo). Rationale: `<=` and "union of the FDR list with P < pcutoff" are
identical in all cases (pcutoff is the max of FDR raw-Ps, so the FDR set is a
subset of P <= pcutoff); `<=` is the minimal change. A genuinely empty screen
(0 FDR passes and 0 raw-P passes) still aborts with the existing
"No statistically significant features found" message; that behavior is
intended and stays.

### 1.2 Minimum-feature guard for RF-FS

Folds with exactly 2 selected features (p=2, mtry=1) hit a randomForest
C-level error: `Error in newx$cptable[length(keep), 1L] <- cp: number of items
to replace is not a multiple of replacement length`. The per-fold tryCatch in
the ncv functions already falls back to all features on this error, which is
the behavior we want; make it explicit so the C-error path disappears:

- `RBioFS/R/rbioRF_initialFS.R`, function `rbioFS_rf_initialFS` (line 205):
  near the top (after the input dimension checks, before the `nTimes` loop), if
  `ncol(x) < 3`: print a note (fewer than 3 features, skipping initial FS,
  using all features) and return early with all features selected.
- `RBioFS/R/rbioFS_rf_sfs.R`, function `rbioFS_rf_SFS` (line 191): same guard
  (reachable when the screen passes exactly 2 features into SFS).

Before implementing, read the caller code in `rbioClass_svm.R` (the `fs <-
tryCatch({ rbioFS_rf_initialFS(...); rbioFS_rf_SFS(...) })` block in each ncv
variant): the early return must satisfy every field the callers read
(`$training_initial_FS`, `$feature_initial_FS`, `$selected_features`, and the
global object names `svm_nested_iter_<i>_initial_FS` / `_SFS` that
`cv_ml_svm.R` later uses for SFS plotting via `get()`). If a clean early return
cannot cover all consumers, the acceptable fallback is: keep the existing
error-and-catch behavior but pre-check `ncol(x) < 3` in the ncv caller and skip
both RF calls there (with a note), which is structurally the same as the
caught fallback.

### 1.3 Immediate error propagation (outer FS loop)

`RBioFS/R/rbioClass_svm.R`, lines 785 (base) and 1987 (v3). Replace:

    nested_cvfs.list[] <- foreach(i = 1:cross.k, .packages = c("foreach", "RBioFS"), .errorhandling = "stop") %do% nested_cvfs_func(i)

with a plain sequential loop:

    for (i in 1:cross.k) nested_cvfs.list[[i]] <- nested_cvfs_func(i)

Behavior-identical except a failing fold k now aborts at fold k instead of
after fold 10. Do NOT change line 800 (the `nested_cvm` evaluation loop),
`RBioFS/R/legacy.R:422`, or v2's `nestedcv_func` loop at line 1370 (it uses
`.errorhandling = "pass"` by design).

### 1.4 Regression test for the pcutoff edge

Add `RBioFS/tests/testthat/test-rbioClass_svm_ncv_fs_uni_pcutoff.R` (pattern:
the existing `test-rbioClass_svm_*.R` files in the same directory). Goal:
construct a small classification problem where the in-fold univariate screen
returns exactly one FDR-significant feature in at least one fold, with
`univariate.fs = TRUE`, `uni.fdr = TRUE`, small `cross.k` and small `ntree`
values (runtime target < 30 s). Assert: the call completes without a "No
statistically significant features found" error and `selected.features` is
non-empty for the failing-mode data. If a deterministic fold-level construction
proves brittle (the screen must land on exactly one FDR survivor), the
acceptable minimum is a table-driven test that replicates the four-line
pcutoff/selection expression and asserts: 1 FDR survivor -> 1 selected
(pre-fix this fails), >= 2 FDR survivors -> at least the sub-max-P features
selected, 0 FDR survivors -> raw-P screen at `uni.alpha`. Prefer the
function-level test; record which one landed.

### 1.5 Version bump, reinstall, package verification

- `RBioFS/DESCRIPTION`: `Version: 0.8.3-20261126` -> `0.8.3-20261202`.
- Rebuild `man/` only if roxygen comments were touched (1.2 may touch them).
- `R CMD INSTALL RBioFS` (installs into the system library).
- Confirm in a fresh R session: `packageVersion("RBioFS")` is the new version,
  `deparse(RBioFS::rbioClass_svm_ncv_fs_v3)` shows `<= pcutoff` and the for-loop.
- Run the package test suite (`Rscript -e 'testthat::test_local("~/Documents/git_repo/git_RBioFS/RBioFS")'`)
  and confirm all tests pass, including the new one.

Phase 1 done when: tests green, installed version bumped, deparse checks pass.

---

## Phase 2 prompt: repo changes (git_nmt_commandline)

Work in the repo root. The D1 follow-up section of
`docs/sessions/session-20261130-k_option_deprecation.md` is already written; do not
re-document the forensics.

### 2.1 Same pcutoff edge in the whole-dataset univariate screens

These feed plots/`_w_prior.csv` only (not the ML step since the 2026-11-26
audit), but carry the identical boundary bug. Change only the FDR-derived
pcutoff selection lines to `<=`; leave raw-`UNI_ALPHA` threshold comparisons
and the multi-contrast branches (already `<=`) as-is:

- `R_files/univariate.R:319`   -> `fit_dfm$P.Value < pcutoff` to `<= pcutoff`
- `R_files/univariate_2d.R:300` -> same
- `R_files/reg_univariate.R:194` -> same
- `R_files/reg_univariate_2d.R:179` -> same

Note (do not change): `reg_univariate.R` / `reg_univariate_2d.R` use
`adj.P.Val < UNI_ALPHA` (strict) where the package uses `<=`; that is threshold
semantics, out of scope here.

### 2.2 AGENTS.md

In the "Known residual leakage" paragraph, replace the sentence:

    Also known: conn CV-only with CVUNI=TRUE (-u/-k) hard-terminates R mid
    nested CV (package-level, see docs/sessions/session-20261130-k_option_deprecation.md,
    residual D1).

with a one-liner stating D1 was resolved: no hard termination occurred; the
failure was the designed fs_failure path triggered by the RBioFS pcutoff edge,
fixed in RBioFS 0.8.3-20261202; point to
`docs/sessions/session-20261202-d1_root_cause_and_fix_plan.md`.

### 2.3 Canary coverage: U2 (group canary + -u, the R5 case)

Add a case to `data/leakage_canary/run_canaries_conn.sh` (mirror the U1 call):

    run U2_cvonly_u u2_cvonly_u \
      -i "$CAN/canary_data/canary_conn_group.mat" $CONN_COMMON -u -x

Contract (document it in the header "What it checks" block): post-fix, the run
completes (exit 0), the nested-CV AUC is at the honest signal level (roughly
0.5-0.75, definitely NOT ~1.0: the group canary fingerprint is subject-level,
so group-aware CV must not see it), and the model RData is saved. Pre-fix
behavior was `fs_failure` (fold 3, "No statistically significant features
found"), which is the regression signal if it reappears. Add `u2_cvonly_u` to
the final AUC-summary loop. U2 uses the default config (ntree 501); expected
runtime ~2-4 min on this canary, acceptable for the suite. If it proves too
slow, add a U2-only config with ntree=301 (like `config_uk`) and note the
leakage semantics are unchanged.

Phase 2 done when: the four univariate lines are `<=`, the AGENTS.md bullet is
updated, and U2 is in the canary script with its contract documented.

---

## Phase 3 prompt: verification matrix

Run from the repo root. Use a fresh scratch dir (e.g.
`/private/var/folders/h0/y9lck4c90jzgw8k3xs0h6zlc0000gn/T/opencode/d1fix/`).
Requires Phase 1 (reinstalled package) and Phase 2 (canary U2) to be complete.

### 3.1 The original D1 repro (must now PASS)

    T=<scratch>/v1
    bash connectivity_ml.sh \
      -i data/leakage_canary/canary_data/canary_conn_group.mat \
      -a data/leakage_canary/canary_data/annot_conn.csv \
      -s sampleid -g groupid \
      -n data/leakage_canary/canary_data/nodes_conn.csv -d node_id -r region \
      -c "TC-HC" -u -x -o $T

Expected: exit 0; `svm_nested_iter_{1..10}.*` artifacts present (folds 3, 4, 7,
9, 10 previously stopped at the screen and now proceed with >= 1 feature);
`cv_only_canary_conn_group_final_svm_model.Rdata` saved and carrying
`dat_transform_param`; the AUC lines in `canary_conn_group_svm_results.txt` at
the honest level (~0.5-0.75, NOT ~1.0); no "No statistically significant
features found" and no cptable error anywhere in the results file.

### 3.2 Full conn canary suite (regression guard)

    bash data/leakage_canary/run_canaries_conn.sh <scratch>/suite

Expected: G1 AUC ~0.6-0.75 (group-aware honesty); T1/T2 transform-fit
verification PASS (the fixes do not touch transforms; if verification breaks,
stop and report, do not "fix" the canary); U1 completes with an honest AUC
(0.581 pre-fix; a small shift is acceptable because `<=` can add at most one
feature per fold with >= 2 FDR passes; the contract is honest-not-~1.0 and F_subj
edge `1_2` NOT selected); U2 per 3.1.

### 3.3 2D classification canary (v3 path on 2D data)

    bash train_class.sh -i data/leakage_canary/canary_data/canary_group.csv \
      -s subjectid -g groupid -c "TC-HC" -u -x -o <scratch>/v2

Expected: exit 0, honest AUC (strong-signal canary: ~0.8-0.9, NOT ~1.0). This is
the R1 command from the 2026-11-30 doc with `-u` instead of `-k`.

### 3.4 Regression pipeline, base variant (optional, cheap)

`reg_ml_svm.R` / `cv_reg_ml_svm.R` use the base `rbioClass_svm_ncv_fs` (also
fixed in 1.1). Re-run the R7c command from the 2026-11-30 doc
(`train_reg.sh` on the ordinally-encoded `working_el_rev2_effort` data, now
with `-u`) to confirm the base variant no longer hits the pcutoff edge. The run
may still fail on data-specific issues; only the D1-mode failure
("No statistically significant features found" with FDR passes > 0) is in scope.

### 3.5 Install + package suite re-check

Fresh R session: `packageVersion("RBioFS")` == 0.8.3-20261202; package test
suite green.

### Done criteria (all must hold)

1. 3.1 exits 0 with honest AUC and no D1-mode error.
2. 3.2 all canaries green per their contracts.
3. 3.3 green.
4. Package tests green; installed version bumped.
5. Docs current: D1 follow-up section in the 2026-11-30 doc, AGENTS.md bullet
   updated, and the Status line in this file flipped to "resolved".

## Notes / known non-issues

- The "after outer fold ~6/10" wording in D1 is an artifact misread (last FS
  files on disk were fold 6's); do not reintroduce it in docs or commit
  messages.
- `foreach(..., .errorhandling = "stop") %do%` deferring errors until after the
  loop is documented foreach behavior, verified empirically on this machine
  (2026-12-01); the for-loop replacement in 1.3 is the intended mitigation.
- The R5U retry run in the same scratch dir shows byte-identical behavior to
  R5 (deterministic, seed 1) - the forensics reproduce cleanly.
