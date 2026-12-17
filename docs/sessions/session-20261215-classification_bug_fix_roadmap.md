# Session 2026-12-15 — Classification bug fix roadmap (ordering & priorities)

## Metadata

- **Date:** 2026-12-15
- **Input:** `docs/sessions/session-20261215-classification_bug_assessment.md` (3 critical, 12 high, 30 medium, 24 low; ~69 unique findings after the §9 methodologist rerun).
- **Nature of this document:** a **road map only** — it fixes the *order and priority* of remediation and the *batching* of findings into work units. It deliberately does NOT prescribe diffs, line-level changes, or detailed instructions. A subsequent agent must turn each phase below into a detailed plan (per the repo's `assessment_and_fix_plan` convention) before touching code.
- **Scope:** classification module only, per the assessment. Regression files, `z_legacy/`, `experimental.R`, `test*.R` are out of scope.

## Guiding principles for sequencing

1. **Make the product usable before making it honest.** The prediction path is dead end-to-end (S-C2 → S-C1/S-H1 → R-C1). Nothing downstream of Phase 1 can even be exercised without these fixes, so they come first regardless of severity ranking within the batch.
2. **Silent wrong results outrank loud crashes once things run.** After Phase 1, the most dangerous remaining defects are the ones that corrupt reported numbers without erroring (M-F1, M-F2, M-F3, B-N3, B-N5, B-N11, S-M9, R-H4). These are Phase 2.
3. **Batch by file, not by severity.** Several findings share one file and one read of that file fixes them together (e.g. all four `*_ml_svm*.R` share the `sampleIds` fix). Phases below list file batches so the implementer opens each file once.
4. **Every phase lands with verification.** The repo has no test suite; `data/leakage_canary/` + `run_canaries.sh` is the only executable regression surface. Each phase must state which canary entries it adds or extends (see §Verification).
5. **No behavior contract changes without a maintainer decision.** Two items (M-F5 inert knob, R-L8 minmax/zscore semantics) are contract questions, not pure bugs; they are quarantined to a decision phase rather than silently "fixed."
6. **delegation:** delegate to subagents in a sequential manner where appropriate and possible, to reduce context piling.  

---

## Phase 1 — Restore a functional prediction path (Critical + blockers)

**Goal:** `train_class.sh -l ... → predict_class.sh` and the connectivity equivalents run end-to-end on a clean checkout with a fresh `-o` dir. Nothing else is verifiable until this lands.

**Findings:** S-C2, S-C1, R-C1, S-H1, R-H1, R-H2, M-F7 (R-H6).

**File batches:**

| Batch | Files | IDs |
|---|---|---|
| 1a. Shell source-time & dir creation | `scripts/pred_config_init.sh`, `scripts/sys_check.sh` (or the pred sys_init files), `predict_class.sh`, `connectivity_predict.sh` | S-C2, S-C1 |
| 1b. Literal-string & model-artifact | `connectivity_predict.sh`, `ml_svm_nofs.R`, `cv_ml_svm_nofs.R`, `pred_classif.R` | S-H1, R-C1 |
| 1c. Path resolution / `setwd` | `ml_svm*.R`, `cv_ml_svm*.R`, `univariate*.R`, `pred_dat_process*.R`, `pred_classif.R` (the whole `RES_OUT_DIR` family) | R-H1 |
| 1d. Single-feature mode crash paths | `cv_ml_svm.R`, `ml_svm.R` | R-H2, M-F7 |

**Sequencing notes:**
- 1a is a prerequisite for even *testing* the rest; it should be the first commit and is likely near-trivial (one character + dir creation), but it must be verified by an actual clean-checkout prediction run, not `bash -n` alone.
- 1c (R-H1) touches the largest file set and has the widest regression surface in the repo; it may warrant its own mini-session and its own canary run (default `-o .` flow, every stage).
- R-C1 has a design choice to make at detail-plan time: add the field to the two nofs writers (changes model RData contents — note in README version history) vs. a fallback in `pred_classif.R` vs. both (recommended: writers persist an explicit full-feature list, prediction falls back with a warning for legacy models).
- R-C1's false-success exit (empty stdout + `predict_class.sh` exit 0) must be fixed in the same batch; otherwise Phase 1's "end-to-end works" criterion is unfalsifiable.

**Acceptance gate:** on a clean checkout, with default `-o` (auto-created) and with a fresh custom `-o`: (a) regular FS train → predict; (b) `-l` nofs train → predict; (c) conn train → conn predict; (d) single-feature dataset, FS mode, regular and CV-only; (e) deliberately broken model path → nonzero exit with a real error message, never the false-success banner.

---

## Phase 2 — Silent-correctness fixes in training (High, results-corrupting)

**Goal:** every number the results files report is computed the way the repo's contract claims. This is the phase that determines whether the leakage-proof claim in AGENTS.md holds for the final-model path.

**Findings:** M-F1, M-F2 (+ R-M16 extension), B-N3, B-N5, B-N11, R-H4, R-H5, S-M9, M-F3, B-N6.

**File batches:**

| Batch | Files | IDs | Notes |
|---|---|---|---|
| 2a. `sampleIds` into final-model fits | `ml_svm.R`, `ml_svm_nofs.R`, `cv_ml_svm.R`, `cv_ml_svm_nofs.R` | M-F1, B-N5 | One pattern, four call sites. Fix-time verification required: confirm the installed RBioFS forwards `sampleIds` into `rbioClass_svm_perm` refits (assessment §9.5 says B-N5 is fixed "for free" only if so — if not, file a package-side follow-up and record it). Also verify `tune.method="boot"` remains unfixed-by-this and decide whether to warn. |
| 2b. Regular-mode nested CV contract | `ml_svm.R` (mirroring the already-correct `cv_ml_svm.R:156-169` pattern) | M-F2, R-M16 | Feed raw data + explicit `zscore=`/`minmax=` flags. The log2-on-z-scored-data NaN sub-claim is *suspicion* only; the detail plan must re-verify against installed package source before relying on it. |
| 2c. Sentinel channel | `cv_ml_svm.R`, `ml_svm.R` (sink boundaries); shell `train_class.sh`, `connectivity_ml.sh` (verify the `case` branches go live) | S-M9 | Fix is "sentinel outside sink and/or nonzero exit"; detail plan picks one channel and mirrors it in both scripts. |
| 2d. nofs handler & save-safety | `ml_svm_nofs.R`, `cv_ml_svm_nofs.R` (+ `ml_svm.R`, `cv_ml_svm.R` for the shared save-fragility pattern) | R-H4, R-M3, R-M4/M-F8, B-N3 | R-H4 is the one-char `<<-`; B-N3 is the one-char `CONFIG_LIST$`; the save-list pre-initialization is a small structural fix. Same read, one commit. |
| 2e. Per-class AUC extraction | the four ROC/AUC loop sites + `dat_transform.R` (`group_aware_svm_cv` level handling) | M-F3, B-N6 | Name-based extraction keyed on class labels, not positions. B-N6 (fold-missing-class levels) is an in-repo trigger for the same failure mode; fix together. Runtime confirmation of the mislabeling (assessment §8 gap) belongs here: build a small unbalanced multi-class canary that a positional extractor scrambles and a name-based extractor does not. |
| 2f. Single-feature feature list | `ml_svm.R`, `cv_ml_svm.R` | R-H5 | Exclude `sampleid` from the persisted `svm_rf_selected_features`. |
| 2g. Seeding | `ml_svm.R` + three twins | B-N11 | `if (CONFIG_LIST$RANDOM_STATE)` falsy-zero bug; decide at detail-plan time whether `random_state=0` is a legal seed or should be rejected. |

**Sequencing notes:**
- 2a and 2b are the two headline items; do them before 2e because 2e's canary design assumes the surrounding pipeline is already group-aware.
- 2c should land before 2e/2d so that any regression the detail-plan tests introduce surfaces as a real sentinel, not a swallowed one.
- B-N5 verification (package perm-unit behavior) is a *dependency check*, not a fix; if RBioFS does not forward `sampleIds` into perm refits, record it as a package follow-up in this session's notes and do not hack around it in-repo.

**Acceptance gate:** new canary entries in `data/leakage_canary/` (or a new `docs/`-referenced canary set) covering: repeated-sampleid dataset where row-level tuning leaks (M-F1/B-N5 canary); regular-mode nested-CV with `minmax_norm=TRUE` where in-fold data is checked raw (M-F2 canary); unbalanced fold-missing-class case (M-F3/B-N6 canary); single-feature `-l` run reaching `save()` (B-N3 canary); `random_state=0` producing bit-identical repeated runs (B-N11 canary). All existing canaries (incl. RG1-RG3) still pass.

---

## Phase 3 — Prediction-path correctness and UX (High/Medium in the pred flow)

**Goal:** prediction is not just alive (Phase 1) but *right and diagnosable*: features matched by name, transform presence enforced, sentinels reaching the shell, mandatory args validated.

**Findings:** S-H2, S-M1, S-M2, M-F5/R-M10 (decision portion — see Phase 5), R-M11, M-F10, R-M14, S-M8, S-L4, R-L1 (B-N4 upgrade).

**File batches:**

| Batch | Files | IDs |
|---|---|---|
| 3a. Pred shell hygiene | `predict_class.sh`, `connectivity_predict.sh`, `scripts/sys_init_pred_class_conn.sh`, `src/help_var_pred_class_2d`, `src/help_var_pred_class_conn` | S-H2, S-M1, S-M2 (check-before-assign + help swap), S-L2 |
| 3b. Pred R transform enforcement | `pred_dat_process.R`, `pred_dat_process_2d.R` | M-F10, R-M14 (decide: hard error vs warning+proceed on missing/mismatched transform provenance; recommendation: warn loudly and require an explicit opt-out flag, but this is a maintainer call) |
| 3c. Feature order | `pred_classif.R` | R-M11 (reindex by `svm_rf_selected_features` regardless of CSV order; verify against package name-matching behavior at fix time — assessment lists this as suspicion) |
| 3d. Merge/exit-status discipline | `src/utils` (`merge_rdata`), `predict_class.sh`, `connectivity_predict.sh` | S-M8, S-L4 (`-p` validation), R-L1 sentinel-with-quit upgrade |

**Acceptance gate:** predict with a permuted-column CSV yields identical probabilities to the original order; predict against a model RData with `dat_transform_param` removed produces the chosen loud failure (not silent skip); `-a` omitted on conn predict produces a clean arg error; help text for each pred script matches its actual flags.

---

## Phase 4 — Shared-layer robustness (Medium shell/R infrastructure)

**Goal:** the shared shell/R layer stops losing information: paths with spaces, macOS `~`, filename truncation, silent fallbacks, NA handling.

**Findings:** S-M3, S-M4, S-M6, S-M7, S-L3, S-L5, S-L9, S-L10, R-M1, R-M5, R-M6, R-M7, R-M8, R-M9, R-M12, R-M13, R-M15.

**File batches:**

| Batch | Files | IDs | Notes |
|---|---|---|---|
| 4a. Path/OS layer | `src/utils`, all four `sys_init_class_*`/`sys_init_pred_class_*` | S-M3 (quoting), S-M4 (Darwin test + brew), S-M6 (`${VAR%.csv}`), S-M7 (macOS `expand_path`), S-L9 (double-source in `connectivity_predict.sh` header), S-L10 | One read of `src/utils`; quote-audit all call sites. |
| 4b. Transform robustness | `dat_transform.R`, `input_dat_process*.R` | R-M1/M-F9 (warn on missing config), R-M5 (zero-variance guard), R-M6 (na.rm), R-M7 (`as.character()` comparison — latent but cheap) | These harden the leak-free core; must not change fitted-parameter semantics for existing valid inputs (canary-guarded). |
| 4c. Univariate/PLS-DA consistency | `univariate*.R`, `plsda_val_svm.R`, `cv_plsda_val_svm.R` | R-M12 (mirror the `<=` pcutoff fix in multi-contrast branches), R-M13 (pick the canonical ROC filename and fix producer+messages together), R-M15 (+ B-N8 note: cv twin has no wrapper at all), R-M2 (align plsda twins' centering/maxit) | R-M12 is a documented-contract item (AGENTS.md claims the fix was mirrored); prioritize inside this batch. |
| 4d. CV guard parity | `cv_ml_svm*.R` | R-M8 (add `conflicting_sampleid` guard), R-M9 (align visualization transform order with regular twin) | |

**Acceptance gate:** a dataset with a space in `-i`/`-o`, a `~user` path, and a dotted filename (`a.v1.csv`) round-trips training→prediction; a config with both transform flags FALSE plus a missing config RData warns instead of silently degrading; conn input with a constant edge no longer yields NaN parameters.

---

## Phase 5 — Contract decisions & documentation alignment (needs maintainer input before coding)

**Goal:** resolve the items that are *decisions*, not defects, and align messages/docs with whatever is decided. Do not let these block Phases 1-4; run them in parallel as a short decision meeting, then batch the edits.

**Items:**

1. **M-F5/R-M10 — `NEWDATA_CENTER_SCALE` knob:** wire it to `center.scale.newdata`, remove the knob, or document it as inert. (Current default behavior — always re-center with training params — is the statistically correct one; recommendation: remove or document.)
2. **R-L8 — minmax+zscore semantics:** shell message claims equivalence to zscore-only, but `fit_dat_transform` applies them sequentially and repo "zscore" is mean-subtraction without scale. Fix the message, or the code, or both — maintainer call on intended semantics.
3. **S-M5 — config override surface:** decide whether `config_init*.sh` should whitelist variables (block `OUT_DIR`, flags, `CONF_CHECK` from user configs) and whether sourcing untrusted configs needs a warning. Behavioral change → explicit maintainer sign-off.
4. **M-F11 — "Final CV" selection-bias labeling:** pure reporting change; add a note in the results-file header that the final-CV estimate is selection-inflated by design.
5. **B-N7 — estimator labeling:** results file prints `svm.cross.k=0` and `svm.cross.k=K` numbers side by side; decide on relabeling.
6. **M-F6 — PLS-DA group-awareness:** `rbioClass_plsda` has no group parameter; fixing in-repo means pre-grouping segments manually or a package-side feature request. Record the decision (likely: document the limitation in AGENTS.md + README, file package follow-up) rather than a speculative workaround.

---

## Phase 6 — Low-batch sweep (cosmetic, help text, dead code)

**Goal:** burn down the remaining ~24 Lows in per-file batches; nothing here should need cross-file coordination, so this is parallelizable and low-risk.

**Batches (suggested groupings):**

- **6a. Help/typos:** S-L1, S-L2 residue, S-L6 (stale `_w_prior.csv` advertising), "Progream"/"direcotry"/"Copnstructing", S-L7/R-L11 (`connectivity_ml.sh` error-handling parity with `train_class.sh`).
- **6b. Dead code:** R-L2, R-L6, S-L5 dead vars, S-L9 residue, `AFLAG` dead variable (after 3a gives it a purpose).
- **6c. Messaging:** R-L3 (NCOMP warning text), R-L4, R-L5, R-L10 (sentinel-in-sink family residue), S-M13-adjacent message fixes already covered in 4c.
- **6d. Validation edges:** R-L7 (`TRAINING_PERCENTAGE` bound), S-L3 (positional args), R-L9 (repeated sampleids in univariate — investigate before fixing; suspicion-grade), R-L12 (group names containing `-`).
- **6e. M-F4:** the downgraded `adjCV` expression — replace with a real balance test (max/min ratio) while the file is open for 6c.

**Acceptance gate:** `bash -n` clean on all shell files; R scripts parse; no results-file wording changes behavior (diff review only).

---

## Cross-cutting verification plan (applies to every phase)

1. **Canary-first:** extend `data/leakage_canary/` + `run_canaries.sh` with one entry per fixed High finding *before or with* the fix; the canary must fail on the pre-fix code (proves the bug was real) and pass after. Entries proposed in Phase 2 gate: GC-group-aware-tuning (M-F1/B-N5), GC-raw-nested-cv (M-F2), GC-auc-labeling (M-F3/B-N6), GC-nofs-single-feature (B-N3/R-H5), GC-seed-zero (B-N11), GC-sentinel-channel (S-M9).
2. **Existing suite must stay green:** all prior canaries including RG1-RG3 and the 2026-11-26/28/30/12-06/12-09 entries.
3. **Suspicion items get verified, not fixed blind:** R-M11 (feature order), R-L9 (limma duplicates), R-M2 harm, M-F2 log2-NaN sub-claim — each detail plan must read the installed package source or run a minimal repro before changing code (assessment §8).
4. **Clean-checkout smoke test** after Phase 1 and again after Phase 4: fresh clone, sample data, default and custom `-o`, both training modes and prediction, no manual directory creation.
5. **README version history:** per repo convention, substantive fixes get a dated `A.A.A-YYYYMMDD` entry; Phase 1 and 2 fixes qualify. Session-file updates do not.
6. **No behavior change without a canary:** any fix that alters a reported number or a file's contents (model RData fields, results-file wording) must state which canary or smoke test covers it.

## Recommended execution order summary

| Order | Phase | Theme | Blocking? |
|---|---|---|---|
| 1 | Phase 1 | Prediction path alive (Critical) | Blocks all testing |
| 2 | Phase 2 | Silent correctness in training | Blocks trust in any results |
| 3 | Phase 5 | Contract decisions (parallel, short) | Blocks only 3b and 6e |
| 4 | Phase 3 | Prediction correctness/UX | — |
| 5 | Phase 4 | Shared-layer robustness | — |
| 6 | Phase 6 | Low sweep | Parallelizable |

## Handoff instructions for the next agent

- Start with **Phase 1, batch 1a** as a standalone detailed plan (`session-YYYYMMDD-phase1a_..._fix_plan.md`), because it is tiny, unblocks everything, and validates the workflow.
- Each subsequent phase becomes its own detailed assessment-and-fix-plan session before any code change, per repo convention.
- Do not re-litigate severities; the assessment's §9 adjudication is the settled baseline. New evidence that contradicts it should be recorded as an addendum to the assessment, not silently re-ranked here.
- Open questions requiring maintainer input are quarantined in Phase 5; everything else can proceed on the recommendations given.