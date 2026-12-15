# DEV prompts

## dev environment setup

**docs:**

- under doc/, create a sessions/ folder to store session notes and summaries
- move all the session summaries and notes from the root directory to doc/sessions/ folder
- rename the session summary files with the following format: `session-YYYYMMDD-topics.md` where `YYYYMMDD` is the date of the session, and topics is a underscore-separated list of the main topics discussed.
- Update AGENTS.md to reflect these changes
- Commit and push the changes to the nightly branch

## data transformation updates

**planning:**
Assess the code base and come up with a plan to move the data transformation code (e.g. R_files/input_data_process_2d.R, R_files/input_data_process.R) after train/test split. This is to avoid data leakage and ensure that the data transformation is done only on the training set and then applied to the test set.

implement the plan.  

save a session summary to /docs. This will help in understanding the flow of data and how the transformations are applied.

**update AGENTs.md and project_workflow figure:**
based on the latest changes (context: session summaries under docs/sessions/) , update the docs/project_workflow figure, and AGENTS.md

Update the /project_workflow figure for the following: (1) fix some texts in the text boxes that contain html tags, (2) the graph looks pretty messy: cleanup the layout. 

save a session summary to /docs. This will help in understanding the flow of data and how the transformations are applied.  

**update zscore and minmax transformation behavior:**
update the zscore and minmax transformation behavior as following: (1) the order of the transformation should be zcore -> minmax. (2) remove the warning message when both zscore and minmax are applied: "minmax_norm=TRUE, zscore_standardization=TRUE: equivalent to zscore_standardization=TRUE only." (3) update the transformation behavior in the config_template_for_classification and config_template_for_regression. 

Based on the final plan, please write a session summary to /docs, and a thorough and detailed instruction (i.e. prompt) as part of the summary. This will help in implementing on a dependency level. 

**debug and update the data transformation code for train_class.sh:**
RBioFS and e1071mc have all updated with leakage-proof and group aware data handling. Test if the current train_class.sh is now completely leakage-proof and group aware. If not, debug and update the data transformation code to ensure that it is leakage-proof and group aware. USE subagents to delegate and offset context piling. When done, export a session summary to /docs. This will help in understanding the flow of data and how the transformations are applied.

**debug and update the data transformation code for connectivity_ml.sh:**
train_class.sh has been updated to be leakage-proof and group aware. Test if the current connectivity_ml.sh is now completely leakage-proof and group aware. If not, debug and update the data transformation code to ensure that it is leakage-proof and group aware. USE subagents to delegate and offset context piling. When done, export a session summary to /docs. This will help in understanding the flow of data and how the transformations are applied. References session summary: docs/sessions/session_20261128_leakage_group_awareness.md

**-u and -k options for train_class.sh and connectivity_ml.sh:**
Now that the leakage-proof and group aware data transformation code is implemented, assess if the -u and -k options are functionally the same. If so, move -k as decremented option and -u as the main option. In this case, -k option is only there for compatibility. Update the help documentation (i.e. -h, --help), and add a WARNING message if users use the deprecated -k option and explain briefly why -k is deprecated. If not, keep both options. Use sub-agents to delegate and offset context piling. When done, export a session summary to /docs. This will help in understanding the flow of data and how the transformations are applied.

## Residual fixes

**D1:**

Please see the following issue that was found by R5 (ref: docs/sessions/session_20261130_k_option_deprecation.md):
D1 (found by R5): conn CV-only with in-fold univariate (cv_ml_svm.R + rbioClass_svm_ncv_fs_v3, univariate.fs=TRUE) hard- terminates R mid nested CV (after outer fold ~6/10) with no error message — not catchable by the tryCatch in cv_ml_svm.R, no crash report found. Pre-existing: this path is only reachable via -u (old -k for conn ran CVUNI=FALSE), so the deprecation did not change who hits it. A baseline CVUNI=FALSE run did not crash but timed out at ~15 min (slow, separate issue). Needs a dedicated RBioFS/package-level investigation.

Assess and come up with a plan to fix this issue.

**D1 fix: phase 2**
Please implement the phase 2 plan "Phase 2 prompt: repo changes (git_nmt_commandline)" from here: docs/sessions/session_20261202_d1_root_cause_and_fix_plan.md

Context: Phase 1 plan has been implemented for RBioFS. 

Use sub-agents to delegate and offset context piling. When done, export a session summary to /docs.

**D1 fix: phase 3**
Please implement the phase 3 plan "Phase 3 prompt: verification matrix" from here: docs/sessions/session_20261202_d1_root_cause_and_fix_plan.md

Context: Phase 1 and 2 plans have been implemented for RBioFS and this repo, respectively. 

Use sub-agents to delegate and offset context piling, if needed. When done, export a session summary to /docs.

**Recommendation fix:**
Please assess the recommendation fix "Recommendation (not done, out of scope)" from here: docs/sessions/session_20261130_k_option_deprecation.md. Come up with the plan to implement the recommendation fix. Produce a session summary to /docs. The Session summary should include a detailed instruction (i.e. prompt) to implement the recommendation fix. 

Assess if the recommendation fix is feasible to implement, here: docs/sessions/session_20261205_numeric_y_validation_plan.md. If so, implement the recommendation fix. Use sub-agents to delegate and offset context piling, if needed. When done, export a session summary to /docs.

**Regression nested CV/final-CV estimate: fix:**

Please assess the recommendation fix "Regression nested CV / final-CV estimate" from here: docs/sessions/session_20261130_k_option_deprecation.md. Come up with the plan to implement the recommendation fix. Produce a session summary to /docs. The Session summary should include a detailed instruction (i.e. prompt) to implement the recommendation fix. 

Assess if the recommendation fix (i.e. detailed instruction, or prompt) is feasible to implement, here: docs/sessions/session_20261206_reg_nested_cv_group_awareness_plan.md. If so, implement the recommendation fix. Use sub-agents to delegate and offset context piling, if needed. When done, export a session summary to /docs.

**CV-only PLS-DA validation (cv_plsda_val_svm.R): fix:**

Please assess and fix "CV-only PLS-DA validation" from here: docs/sessions/session_20261130_k_option_deprecation.md. Come up with the plan to implement the fix. Produce a session summary to /docs. The Session summary should include a detailed instruction (i.e. prompt) to implement the fix. 

Verify the recommendation fix (i.e. detailed instruction, or prompt), found here: docs/sessions/session_20261209_cv_only_plsda_val_leak_fix_plan.md. If all good, implement the recommendation fix. Test the implementation thoroughly. Use sub-agents to delegate and offset context piling, if needed. When done, export a session summary to /docs.

Is it possible to replace center_scale() with zscore_minmax() in the PLSDA and PLSR functions in the RBioFS package, just as the recent update to rbioClass_svm(), while maintaining compatibility and the leakage proof fix for "CV-only PLS-DA validation" (docs/sessions/session_20261209_cv_only_plsda_val_leak_fix_implementation.md)? If so, present the plan. When done, export a session summary to /docs. The Session summary should include a detailed instruction (i.e. prompt) to implement the fix. 

Verify the recommendation fix (i.e. detailed instruction, or prompt), found here: /Users/jingzhang/Documents/git_repo/git_nmt_commandline/docs/sessions/session_20261210_pls_zscore_minmax_plan_and_zcore_typo_rename.md. If all good, implement the recommendation fix. Test the implementation thoroughly. Use sub-agents to delegate and offset context piling, if needed. When done, export a session summary to /docs.

**misc fixes from session 20261130:**

Please assess and propose solutions for the following issues from here: docs/sessions/session_20261130_k_option_deprecation.md:
- [DONE 2026-12-10] Canary coverage: data/leakage_canary/ covers the two classification pipelines only; no regression canary exists. → 2D resolved 2026-12-06 (RG1-RG3); connectivity regression resolved 2026-12-10 (RG1R-RG3R, data/leakage_canary/run_canaries_conn_reg.sh). See docs/sessions/session_20261210_k_deprecation_residuals_implementation.md.
- [DONE 2026-12-10] data/test_util.sh (scratch) and the generated data/docs/sessions/*.html still carry pre-change -k/_w_prior.csv wording. → test_util.sh aligned with live semantics; both HTML files patched. See docs/sessions/session_20261210_k_deprecation_residuals_implementation.md.
Produce a session summary to /docs. The Session summary should include a detailed instruction (i.e. prompt) to implement the fix. 

**misc fixes from session 20261206:PLSR label mismatch:**

Assess the "Adjacent (not fixed, not in this scope): V5 stdout prints "SVM model file: ..._final_svm_model.Rdata" as a label while the saved model is *_final_svr_model.Rdata — cosmetic label mismatch in the PLSR validation display of the conn-regression path." issue from here: docs/sessions/session_20261206-numeric_y_validation_and_plsr_filename_fix.md, to see if it still needs to be fixed. Come up with a plan if so. The Session summary should include a detailed instruction (i.e. prompt) to implement the fix.

Verify the fix plan (i.e. detailed instruction, or prompt), found here: docs/sessions/session-20261212-svr_model_label_assessment_and_fix_plan.md. If all good, implement the fix. Test the implementation thoroughly. Use sub-agents to delegate and offset context piling, if needed. When done, export a session summary to /docs.

**misc fixes from session 20261209:rbioReg_plsr perm fix:**  

Assess the "rbioReg_plsr_perm verbose-branch perm.method bug remains (pre-existing, unreachable with verbose = FALSE)." issue from here: docs/sessions/session-20261209-cv_only_plsda_val_leak_fix_implementation.md, to see if it still needs to be fixed. Come up with a plan if so. The Session summary should include a detailed instruction (i.e. prompt) to implement the fix.

Verify the fix plan (i.e. detailed instruction, or prompt), found here: docs/sessions/session-20261213-rbioReg_plsr_perm_verbose_bug_assessment_and_fix_plan.md. If all good, implement the fix. Test the implementation thoroughly. Use sub-agents to delegate and offset context piling, if needed. When done, export a session summary to /docs.

**misc fixes from session 20261209:reassess and sanity check:**  

Assess the "Pre-fix saved model RData: new perm code is consistent with old objects (centerX$scale exists; refit on raw inputX reproduces the old full fit), per the plan's compatibility note. Not exercised against a real pre-fix RData in this session beyond the V4 old-build runs." comment from here: docs/sessions/session-20261209-cv_only_plsda_val_leak_fix_implementation.md, to see if it still needs to be fixed. Come up with a plan if so. The Session summary should include a detailed instruction (i.e. prompt) to implement the fix.

Verify the fix plan (i.e. detailed instruction, or prompt), found here:docs/sessions/session-20261213-prefix_rdata_perm_compat_assessment.md. If all good, implement the fix. Test the implementation thoroughly. Use sub-agents to delegate and offset context piling, if needed. When done, export a session summary to /docs.

**misc fixes from session 20261210:min-max inside the validation CV:DECIDED TO FIX IN THE FUTURE but PLAN designed:this is to make PLS CV leak proof:**

Assess the "Phase B (min-max inside the validation CV via a manual per-segment mvrCv replica) remains optional/future; minmax = TRUE + CV/LOO is a designed error meanwhile." comment from here: docs/sessions/session-20261210-pls_zscore_minmax_migration_implementation.md, to see if it still needs to be fixed. Come up with a plan if so. The Session summary should include a detailed instruction (i.e. prompt) to implement the fix.

**misc README.md and version conventions for AGENTS.md:**  

For this item in AGENTS.md:
Version-bump entries are dated `0.5.2-YYYYMMDD` and follow the existing format (module-update categories with bullet items); they record substantive changes only, per the session-notes convention above.

I think it is better to generalize version number convention. `A.A.A-YYYYMMDD` to represent main version `A.A.A` block and nightly dated version block `-YYYYMMDD`. 

Please update


## flowchart updates

**update the flowchart:**
change the flowchart in docs/project_workflow.png (dot file: docs/project_workflow.dot) to reflect the latest changes in the repo. requirements: (1) fix some texts in the text boxes that contain html tags, (2) the graph looks pretty messy: cleanup the layout (inspect both the image and the dot file), (3) make sure all elements are properly aligned and publication ready, (4) instead of using the default graphviz layout, use a more publication-ready layout (e.g. dot, neato, fdp, sfdp, twopi, circo), (5) instead of replacing the current flowchart, create a new flowchart with the name project_workflow_v2.png, and (6) export a session summary to /docs.

## documentation updates

**session summary file naming convention:**
Rename all the session summary files under docs/sessions/ to follow the naming convention: docs/sessions/session_<YYYYMMDD>_<topic>.md. For example, docs/sessions/session_20261128_leakage_group_awareness.md.

**README.md updates:**
Update README.md for the following: (1) bug fix type items are always listed at the bottom of their respective blocks. (2) indentation should follow a logic heirarchy, i.e. more indented items are sub-items of the less indented items above them.

## version bumps

**version bump: 0.5.x-20261201**  

Update the version number in zzz to 0.5.x-20261201. Update README.md to reflect this version number and IF NEEDED, its content. Finally, commit and push to the nightly branch.  

**version bump: 0.5.x-20261205**  

Replace the original flowchart in the README.md with the new flowchart (project_workflow_v2.png). Bump the version number to 0.5.x-20261205. Update README.md to reflect the changes up to the current state, and following the existing format. Commit and push to the nightly branch.

**version bump: 0.5.x-20261206**  

Update the version number in zzz to 0.5.x-20261206. Update README.md to reflect updates up to the current state, following the existing format. Finally, commit and push to the nightly branch.  

**version bump: 0.5.x-20261207**  

Update the version number in zzz to 0.5.x-20261207. Update README.md to reflect updates up to the current state, following the existing format. Finally, commit and push to the nightly branch.

**version bump: 0.5.x-20261210**  

Update the version number in zzz to 0.5.x-20261210. Update README.md to reflect updates up to the current state, following the existing format. Finally, commit and push to the nightly branch.

**version bump: 0.5.x-20261212**  

Update the version number in zzz to 0.5.x-20261212. Update README.md to reflect updates up to the current state, following the existing format. Finally, commit and push to the nightly branch.

**version bump: 0.5.x-20261213**  

Update the version number in zzz to 0.5.x-20261213. Implement the following README.md convention: updates to session summaries/files should not be tracked in the main README.md. Update README.md to reflect updates up to the current state, following the existing format. Finally, commit and push to the nightly branch.

Context: I changed "waterbox" to "ICEBOX" in the README.md version history section. Update README.md convention: ICEBOX is a placeholder for future updates that are not yet ready for release. It indicates that the changes are still in development and may not be stable or fully tested. ICEBOX only exists in the nightly branch and in it, always is placed at the top of the version history section. It is not a release version and should not be used in production. additionally, for the convention updates above, scan the whole README.md and remove all the updates to session summaries/files from the main README.md - caution: do not remove the actual session summary files from the docs/sessions/ folder, only remove the updates to session summaries/files from the main README.md. Update AGENTS.md to reflect these conventions. Finally, commit and push to the nightly branch.

add to AGENTS.md, README.md does not track updates to AGENTS.md as well

**version bump: 0.5.x-20261214**  

Update the version number in zzz to 0.5.x-20261214. Update README.md to reflect updates up to the current state, IF NEEDED, and following the existing format and conventions. Finally, commit and push to the nightly branch.

**version bump: 0.5.x-20261214 and ICEBOX**  

Add the proposed fix to the ICEBOX section of the README.md, as an item with brief description: docs/sessions/session-20261214-pls_minmax_cv_comment_assessment_and_phase_b_plan.md. Finally, commit and push to the nightly branch.

**aggregate items for 0.5.2 under beta:**

Now we are read to merge the nightly changes to the beta branch. The action items are as following:
(1) Aggregate all the changes under `0.5.x-YYYYMMDD` version blocks into a single `0.5.2` version number for the README.md under the beta branch. NOTE: please keep the `0.5.x-YYYYMMDD` style README.md for the nightly branch
(2) Order the items under the new `0.5.2` following the existing convention, e.g. bug fix entries are at the bottom
(3) Beta branch README.md should not include the `ICEBOX` block, i.e. `ICEBOX` is ignored for merging
(3) Bump the beta branch version to `0.5.2`
(4) commit, merge and push to beta branch
Make plan to execute the above  

On the nightly branch, assess the "- The `roc_auc_inter` port assumes `rbioClass_svm_roc_auc_inter()` exists in the installed RBioFS and that its argument names match the ones used (they came from beta's working code, so this held on the machine where beta ran)." claim, according to here: docs/sessions/session-20261215-nightly_to_beta_052_merge_and_roc_auc_inter_porting.md. Explore if anything needs to be fixed on the nightly branch. Once done, export a session summary. 

**nightly version updates:**  

Change the `0.5.x-YYYYMMDD` block names to `0.5.2-YYYYMMDD`, as these items now belong to `0.5.2`.

**starting 0.5.3-YYYYMMDD for nightly:**

Update the version number in zzz to 0.5.3-20261215. We are starting items under `0.5.3` and for nightly, the formatting is `0.5.3-YYYYMMDD`