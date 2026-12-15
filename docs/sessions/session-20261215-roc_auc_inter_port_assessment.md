# Session 2026-12-15: assessment of the `roc_auc_inter` port caveat on nightly

## Scope

Assessed the caveat recorded in `docs/sessions/session-20261215-nightly_to_beta_052_merge_and_roc_auc_inter_porting.md` (Not verified / caveats): the ported `roc_auc_inter` calls assume `rbioClass_svm_roc_auc_inter()` exists in the installed RBioFS and that its argument names match the ones used. Checked whether anything on nightly needs fixing.

## Findings

### 1. The ported code does not exist on nightly

`grep` for `roc_auc_inter` across `R_files/` on nightly: no matches. The three ported call sites live only in beta's `R_files/ml_svm_nofs.R` (training + holdout-test) and `R_files/cv_ml_svm_nofs.R` (training), introduced by the 0.5.2 release commit `91cbf30` on beta. Nightly itself has no code that depends on the caveat, so nothing on nightly is broken by it.

### 2. The assumed function exists in the installed RBioFS

Installed RBioFS version here: `0.8.4.20261213`. Its namespace exports `rbioClass_svm_roc_auc_inter` (alongside `rbioClass_svm_roc_auc`, `rbioClass_svm_cv_roc_auc`, etc.).

### 3. Argument names match

`args(RBioFS::rbioClass_svm_roc_auc_inter)` formals include every argument used at the three beta call sites: `object`, `fileprefix`, `newdata`, `newdata.label`, `center.scale.newdata`, `plot.smooth`, `plot.legendSize`, `plot.SymbolSize`, `plot.xLabelSize`, `plot.xTickLblSize`, `plot.yLabelSize`, `plot.yTickLblSize`, `plot.Width`, `plot.Height`, `verbose`. No partial-name reliance, no unknown arguments.

### 4. `CONFIG_LIST$` keys resolve

The ported calls reference `CONFIG_LIST$SVM_ROC_SMOOTH / _LEGEND_SIZE / _SYMBOL_SIZE / _X_LABEL_SIZE / _X_TICK_LABEL_SIZE / _Y_LABEL_SIZE / _Y_TICK_LABEL_SIZE / _WIDTH / _HEIGHT` and `$SVM_CV_CENTRE_SCALE`. All are defined in nightly's `ml_svm_nofs.R` (CONFIG_LIST lines 44-79) and `cv_ml_svm_nofs.R` (lines 43-78), and the same definitions survive in the merged beta versions of both files (`git show beta:...`).

### 5. Dynamic smoke test passed

Fitted a small `rbioClass_svm` model (radial, tune.cross.k=2) on 10 features of `data/leakage_canary/canary_data/canary_uk.csv`, then called `rbioClass_svm_roc_auc_inter()` with the exact argument sets from both beta call patterns (training-only, and with `newdata`/`newdata.label`/`center.scale.newdata`). Both calls returned objects of class `svm_roc_auc_inter` and wrote `<fileprefix>.svm.roc_inter.pdf`. Temp artifacts removed.

## Conclusion

The caveat is resolved on this machine: the function exists, the argument names match, and the calls execute end-to-end. No code fix is needed on nightly (the port is beta-only anyway) or on beta.

## Postscript (same day): beta realigned to nightly — `roc_auc_inter` dropped

After the assessment, a follow-up decision removed the ported `rbioClass_svm_roc_auc_inter()` calls from beta so that beta follows nightly exactly on ROC plotting. Historical clarification from `git log -S`: nightly never contained `roc_auc_inter`; the calls entered beta's lineage in `a4a2abf` ("0.5.0b1", also on `m_standalone` and `py_models`, not on nightly). Nightly's rewritten scripts use `rbioClass_svm_cv_roc_auc` + `rbioClass_svm_cv_roc_auc_mean` + `rbioClass_svm_roc_auc` only. The 0.5.0b1 inter calls in the non-nofs `ml_svm.R` / `cv_ml_svm.R` were already gone from beta (the nightly merge took nightly's rewrites); the only remaining branch difference in `R_files/` was the three ported inter blocks.

Change applied on beta: `R_files/ml_svm_nofs.R` and `R_files/cv_ml_svm_nofs.R` restored from nightly (removes the three inter call blocks; both files now byte-identical to nightly, parse OK, zero `roc_auc_inter` references). The now-stale "ROC interpolation plots" bullet was removed from the 0.5.2 README block. The `roc_auc_inter` display feature is thereby dropped from beta; nightly's mean-CV-ROC plotting is the single convention on both branches.

## Residual risk (unchanged by this assessment)

- `r_dependency_check.R` installs RBioFS from GitHub `ref = "beta"` with no version pin. If the upstream RBioFS beta branch later removes or renames `rbioClass_svm_roc_auc_inter()`, the ported beta calls would break on a fresh install. Mitigation would live in the RBioFS repo (keep the export) or a version pin in the dependency check, not in this repo's current code.
- The original follow-up (run the classification `-l` canary end-to-end on beta) remains open; this smoke test exercises the ported calls in isolation, not through the full pipeline.