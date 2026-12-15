# Session summary: Phase 3 verification matrix (D1 fix)

Date: 2026-12-05
Scope: Phase 3 of `docs/sessions/session-20261202-d1_root_cause_and_fix_plan.md`
(verification matrix) for the D1 pcutoff-edge fix. Phase 1 (RBioFS
v0.8.3-20261202) and Phase 2 (repo rollout, see
`docs/sessions/session-20261205-phase2_repo_changes.md`) were already implemented.
All runs executed from the repo root with
`random_state=1` (default), default configs unless noted.

Scratch root: `/private/var/folders/h0/y9lck4c90jzgw8k3xs0h6zlc0000gn/T/opencode/d1fix/`
(v1 = 3.1, v2 = 3.3, v3reg = 3.4, suite = 3.2; driver logs `v3_*.log` there).

## Pre-flight (Phase 1/2 state confirmed before running)

- Installed package: `packageVersion("RBioFS")` = `0.8.3.20261202`.
- Deparse of installed `rbioClass_svm_ncv_fs` (base) and `rbioClass_svm_ncv_fs_v3`:
  both show `uni_sig_fs <- as.character(cv_fit_dfm[which(cv_fit_dfm$P.Value <= pcutoff), "feature"])`
  (deparse splits the line, `<=` on the `P.Value` line) and the sequential
  `for (i in 1:cross.k) nested_cvfs.list[[i]] <- nested_cvfs_func(i)` outer
  FS loop. `legacy.R` and v2 untouched, per plan.
- Repo: the four Phase 2.1 lines are `<=`; the only remaining
  `< pcutoff` occurrences are the intentionally-kept multi-contrast
  non-FDR raw-`UNI_ALPHA` branches (`R_files/univariate.R:334`,
  `R_files/univariate_2d.R:315`).
- `data/leakage_canary/run_canaries_conn.sh` contains U2 with its contract
  in the header block and `u2_cvonly_u` in the AUC-summary loop.
- `AGENTS.md` "Known residual leakage" paragraph carries the D1-resolved
  one-liner (gitignored; on disk only).

## 3.1 Original D1 repro — PASS

```
bash connectivity_ml.sh -i data/leakage_canary/canary_data/canary_conn_group.mat \
  -a data/leakage_canary/canary_data/annot_conn.csv -s sampleid -g groupid \
  -n data/leakage_canary/canary_data/nodes_conn.csv -d node_id -r region \
  -c "TC-HC" -u -x -o d1fix/v1
```

- **exit 0** (pre-fix: `fs_failure` exit 1 at 1m44s, folds 3, 4, 7, 9, 10
  stopping at the in-fold screen).
- All 10 outer folds proceeded: 25 `svm_nested_iter_{1..10}.*` artifacts on
  disk in `v1/OUTPUT/` (initialFS/SFS files for every fold).
- Nested-CV AUC **0.686 ± 0.150**, final-CV AUC 0.730 ± 0.188: honest
  level (~0.5–0.75), NOT ~1.0. Group-aware CV does not see the subject-level
  fingerprint. (Total nested accuracy 0.456 ± 0.250, best 0.650 — weak-signal
  group canary, chance-level accuracy is the honest outcome; the contract is
  on AUC.)
- `cv_only_canary_conn_group_final_svm_model.Rdata` saved and carries
  `dat_transform_param` (fields: features, fmin, fmax, fmean, minmax, zscore).
- `canary_conn_group_svm_results.txt`: **zero** occurrences of "No
  statistically significant features found" and of `cptable`.
- Nested CV runtime 1.87 min; total run 6m50s (pre-fix whole run died at
  1m44s).
- Consensus features (threshold 2): `3_5 5_6 1_2 9_10`. Note: `1_2` being
  selected here is expected and not a contract violation — the "F_subj edge
  1_2 must be absent" contract belongs to U1 on the `canary_conn_uk.mat`
  canary, where the fingerprint is a single designated edge. On the group
  canary the subject fingerprint is spread across edges and the AUC contract
  is the leakage check.

## 3.2 Full conn canary suite — PASS

`bash data/leakage_canary/run_canaries_conn.sh d1fix/suite`. Canaries
regenerated deterministically at suite start; all five runs exit 0 (the
`set -e` caveat flagged in the Phase 2 doc never triggered).

| Canary | exit | nested-CV AUC | Contract check |
|---|---|---|---|
| G1 (group canary, FS on, CVUNI=FALSE) | 0 | 0.658 | honest ~0.6–0.75, not ~1.0 — pass |
| T1 (transform, regular, -l) | 0 | (no nested CV) | `verify_transform_fit.R`: "dat_transform_param matches the TRAINING-ONLY fit as required. PASS" |
| T2 (transform, CV-only, -l) | 0 | (no nested CV) | "dat_transform_param matches the WHOLE-DATASET fit (correct in CV-only mode) as required. PASS" |
| U1 (uk canary, -k, config_uk) | 0 | 0.581 | honest (identical to pre-fix 0.581: `<=` added no feature on any fold); selected features `1_3 3_11 2_4 8_15` — F_subj edge `1_2` **absent**; no SFS plot error in all 10 folds (the Phase 1.2 p=2 cptable guard holds) |
| U2 (group canary, -u; the R5/D1 case) | 0 | 0.686 | byte-identical behavior to 3.1 (same data, flags, seed 1); honest, model saved |

- Zero "No statistically significant features found" and zero `cptable`
  occurrences across all five `*_stdout.log` files.
- Transform-fit verification is the key regression guard for "the fixes do
  not touch transforms": both T1 and T2 PASS, so the pcutoff/loop changes
  have no transform side effects.

## 3.3 2D classification canary (v3 path on 2D data) — PASS

```
bash train_class.sh -i data/leakage_canary/canary_data/canary_group.csv \
  -s subjectid -g groupid -c "TC-HC" -u -x -o d1fix/v2
```

(R1 from the 2026-11-30 doc with `-u` instead of `-k`.)

- **exit 0**; in-fold univariate ON (leakage-proof).
- Nested-CV AUC **0.783 ± 0.169** (contract: ~0.8–0.9, NOT ~1.0) — pass;
  final-CV AUC 0.825 ± 0.237.
- Consensus features are all `F_fp*` (the canary's false-positive block);
  the subject-level fingerprint is not scored by group-aware CV.
- The `AUC - TC: 1` line in the results file is the training-set AUC of the
  final model (CV-only mode trains on all data, where the fingerprint is
  visible); it is not a CV estimate and not part of the contract.
- No D1-mode or cptable errors. Total run 19m47s.

## 3.4 Regression pipeline, base variant — PASS

R7c re-run with `-u`. R7b's ordinally-encoded scratch csv no longer exists,
so it was recreated: `data/2_tabular/working_el_rev2_effort.csv` with
`effort` mapped none/low/medium/high → 0/1/2/3 (column name kept as
`effort`), written to the scratch root.

```
bash train_reg.sh -i d1fix/working_el_rev2_effort_encoded.csv \
  -s subjectid -y effort -u -o d1fix/v3reg
```

- **exit 0**, full pipeline green (the plan allowed data-specific failures;
  none occurred). In-fold univariate ON.
- Nested CV 10/10 completed: total nested RMSE 1.035 ± 0.147; consensus
  features: 8; SVR model saved, config merge OK (`dat_transform_param`
  present).
- **No D1-mode failure**: zero "No statistically significant features found"
  with FDR passes > 0 — the base `rbioClass_svm_ncv_fs` pcutoff edge is gone.
- Permutation p = 0.34, identical to R7c's; the small RMSE delta vs R7b
  (0.940) is the recreated ordinal scale (0–3 vs the unknown R7b encoding),
  outside this run's contract. Total run 9m30s.

## 3.5 Install + package suite re-check — PASS

- `packageVersion("RBioFS")` = `0.8.3.20261202` in a fresh R session.
- `testthat::test_local("~/Documents/git_repo/git_RBioFS/RBioFS")`:
  **FAIL 0 | WARN 15 | SKIP 0 | PASS 170**, exit 0. The new
  `test-rbioClass_svm_ncv_fs_uni_pcutoff.R` ran and passed. The 15 warnings
  are pre-existing test noise (transform-test sweep warnings, `stratify is
  ignored for tune.method = "fix"` from the new test itself). The Phase 1.2
  guards are observable in the test output: "Fewer than 3 features provided.
  Skipping initial FS / SFS and using all features." with no randomForest
  `cptable` C error.

## Done criteria status

| # | Criterion | Status |
|---|---|---|
| 1 | 3.1 exit 0, honest AUC, no D1-mode error | met |
| 2 | 3.2 all canaries green per contracts | met |
| 3 | 3.3 green | met |
| 4 | Package tests green; version bumped | met |
| 5 | Docs current (D1 follow-up in 2026-11-30 doc; AGENTS.md bullet; Status line flipped) | met — Status line in the 2026-12-02 plan doc flipped to "resolved" |

**Phase 3 complete: all done criteria hold. D1 is resolved end-to-end.**
