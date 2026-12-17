# Session 2026-12-15 — Phase 1 detailed execution plan: restore the prediction path

## Metadata

- **Date:** 2026-12-15
- **Inputs:**
  - `docs/sessions/session-20261215-classification_bug_fix_roadmap.md` (Phase 1 definition, acceptance gate)
  - `docs/sessions/session-20261215-classification_bug_assessment.md` (findings S-C2, S-C1, R-C1, S-H1, R-H1, R-H2, R-H6/M-F7; §9 rerun)
- **Nature of this document:** the detailed assessment-and-fix plan for **Phase 1 only**, per the roadmap's handoff instructions. Contains the implementation prompt in §6.
- **Scope:** classification prediction path. Batch order 1a → 1b → 1c → 1d, one commit per batch. Phase 2+ items are explicitly out of scope except where noted as flagged gaps (§3).

---

## 1. Assessment of the Phase 1 roadmap

**Verdict: sound and executable as written, with three corrections/additions found during direct code verification (§3).** Every Phase 1 claim was re-verified against the live tree on 2026-12-15 before this plan was written:

| ID | Claim | Verification performed | Result |
|---|---|---|---|
| S-C2 | `pred_config_init.sh:18` backslash + space breaks line continuation | `bash -n scripts/pred_config_init.sh` | Confirmed: `syntax error ... unexpected token '\ '`, exit 2 |
| S-C1 | `PREDICTION/` + `PREDICTION_LOG/` never created | Read `scripts/sys_check.sh:30-31` (only `LOG/`, `OUTPUT/`); `predict_class.sh:33-38` and `connectivity_predict.sh:32-37` redirect into `PREDICTION_LOG/` | Confirmed |
| S-H1 | Literal `"MODEL_FILE"` (missing `$`) | `connectivity_predict.sh:35` vs correct `predict_class.sh:36` | Confirmed |
| R-C1 | nofs save lists omit `svm_rf_selected_features` | Read `ml_svm_nofs.R:412-415` and `cv_ml_svm_nofs.R:332-336` save lists; `pred_classif.R:55` dereferences the object unconditionally | Confirmed |
| R-C1 (false success) | empty stdout → banner + exit 0 | `predict_class.sh:87-94`: only `feature_error` match aborts; empty `sampleid_pred` falls through to the "Pie charts" banner with exit 0 | Confirmed |
| R-H1 | `setwd(RES_OUT_DIR)` + root-relative path reuse | Grep of all 9 files; e.g. `ml_svm.R:127` `setwd` then `:130` `read.csv(DAT_FILE)` with `DAT_FILE="${OUT_DIR}/OUTPUT/..."` (relative); `univariate.R:376` `paste0(RES_OUT_DIR, "/", ...)` after `setwd` | Confirmed |
| R-H2 | `cv_ml_svm.R` single-feature branch has no inits | `:147-152` defines only `svm_rf_selected_features`/`rffs_selected_dfm`; `:619` plots `svm_nested_cv_fs`; `:627-634` saves `rffs_nested_cv_auc`, `final_cv_auc`, `svm_m_training_svm_roc_auc` | Confirmed (twin `ml_svm.R:196-202` initializes all five) |
| M-F7 | `rbioUtil_fscount_plot(NULL)` before `save()` | `ml_svm.R:198` sets NULL, `:749` plots, `:758` saves | Confirmed (package hard-stop per assessment §3 M-F7) |

**Phase-ordering judgment stands:** 1a unblocks everything, 1b makes `-l` → predict work, 1c is the wide-surface path fix, 1d closes the single-feature crash paths. The roadmap's recommendation to take R-C1 as "writers persist the field + prediction falls back with a warning" is adopted (§4.2).

## 2. Sequencing and commit map

| Step | Batch | Findings | Files | Commit |
|---|---|---|---|---|
| 0 | Harness | — | `data/leakage_canary/run_predict_smoke.sh` (new) | `test(canary): prediction-path smoke harness P1-P5` |
| 1 | 1a | S-C2, S-C1 | `scripts/pred_config_init.sh`, `scripts/sys_check.sh`, `connectivity_predict.sh` (APP_NAME line only) | `fix(pred): source-time syntax error + create PREDICTION dirs` |
| 2 | 1b | S-H1, R-C1 | `connectivity_predict.sh`, `predict_class.sh`, `R_files/ml_svm_nofs.R`, `R_files/cv_ml_svm_nofs.R`, `R_files/pred_classif.R` | `fix(pred): MODEL_FILE literal; persist+fallback svm_rf_selected_features; no false success` |
| 3 | 1c | R-H1 | 9 R files (§4.3) | `fix(paths): absolutize RES_OUT_DIR/DAT_FILE/MODEL_FILE before setwd` |
| 4 | 1d | R-H2, M-F7 (+ flagged R-H3, see §3.1) | `R_files/cv_ml_svm.R`, `R_files/ml_svm.R` | `fix(single-feature): init save-list objects; guard fscount_plot(NULL)` |

Each step lands only after its smoke assertions pass (§5). Step 3 additionally requires the **full** existing canary suites (`run_canaries.sh`, `run_canaries_conn.sh`) to stay green because it touches the training path.

## 3. Corrections and flagged gaps (deviations from the roadmap; need maintainer nod, all low-risk)

### 3.1 R-H3 is unassigned in the roadmap (recommend: fold into 1d)

R-H3 (assessment §2, High, confirmed): in `cv_ml_svm.R:248-253,631` and `cv_ml_svm_nofs.R:145-150,334`, `dat_transform_param` is only assigned when `minmax || zscore`, but `save()` lists it unconditionally → `-x` training with both flags FALSE loses the model at save time. The roadmap assigns R-H3 to **no phase**. Since batch 1d already opens `cv_ml_svm.R` to pre-initialize save-list objects, the cheapest correct home is 1d: initialize `dat_transform_param <- NULL` before the conditional block (`save()` accepts NULL members; the prediction side already guards with `!is.null(...)`, per M-F10's current code). The `cv_ml_svm_nofs.R` half belongs to Phase 2 batch 2d (which opens that file for B-N3/R-M3) — do **not** widen 1d to nofs files beyond what R-C1 (1b) already touches.

### 3.2 Acceptance-gate clause "(b) fresh custom `-o`" collides with S-L10 (Phase 4)

`-o <nonexistent dir>` currently falls back to `.` with a stdout warning (`sys_init_class_2d.sh:111-118`, same block in all four sys_init files; S-L10, scheduled for Phase 4). The Phase 1 gate's "fresh custom `-o` (auto-created)" therefore cannot pass until a slice of S-L10 lands. Two options:

- **Option A (recommended, tiny):** pull the minimal S-L10 slice into 1a: replace the fallback-to-`.` branch with `mkdir -p "$OUT_DIR"` in the four sys_init files. Two lines per file, no behavior change for existing valid paths.
- **Option B:** run the smoke harness with pre-created `-o` dirs (matching existing canary convention `mkdir -p "$OUT/$dir"`) and mark the gate clause "auto-created custom `-o`" as deferred to Phase 4.

This plan is written against **Option A**; if the maintainer prefers B, delete the sys_init mkdir edits from step 1 and adjust smoke scenario P0.

### 3.3 Keep R-H5 out of 1d despite adjacency

`ml_svm.R:194` / `cv_ml_svm.R:151` (the `svm_rf_selected_features` list that wrongly keeps `sampleid`) sit in the exact lines 1d edits, and the fix is one character. The roadmap assigns it to Phase 2 batch 2f. **Follow the roadmap**: do not fix it here, or the Phase 2 canary for R-H5 loses its pre-fix failing baseline. Record it in the 1d commit message as a known adjacent defect.

## 4. Batch details

### 4.1 Batch 1a — shell source-time & directory creation (S-C2, S-C1)

**S-C2** — `scripts/pred_config_init.sh:18`: delete the single space after the trailing backslash so the line reads `if [[ -z $cpu_cluster \`. Change nothing else in the file (the tab-indented continuation on line 20 is legal; the S-L9 dead-var test at :58 is Phase 6).

**S-C1** — create `${OUT_DIR}/PREDICTION` and `${OUT_DIR}/PREDICTION_LOG` before the first pred R invocation:

1. `connectivity_predict.sh`: add `APP_NAME="connectivity_predict.sh"` in the variables block (it is the only pred entry point missing it; `predict_class.sh:10` has it).
2. `scripts/sys_check.sh`, after the `LOG/`+`OUTPUT/` mkdir block (:30-31), add a conditional:
   ```bash
   if [ "${APP_NAME:-}" = "predict_class.sh" ] || [ "${APP_NAME:-}" = "connectivity_predict.sh" ]; then
     [ -d "${OUT_DIR}"/PREDICTION ] || mkdir "${OUT_DIR}"/PREDICTION
     [ -d "${OUT_DIR}"/PREDICTION_LOG ] || mkdir "${OUT_DIR}"/PREDICTION_LOG
   fi
   ```
   Guarded on APP_NAME so training output dirs stay clean. Do not touch the commented-out RESULTS_FILES/FIGURES lines.
3. Per §3.2 Option A: in all four `scripts/sys_init_{class_2d,class_conn,pred_class_2d,pred_class_conn}.sh`, the `-o)` branch becomes `mkdir -p "$OUT_DIR"` on the not-a-directory path instead of falling back to `.` (keep a one-line note to stderr; the `OFLAG` semantics are untouched — `OFLAG` is dead per S-L5, leave it).

**Verify:** `bash -n` clean on all touched shell files; smoke P5-style broken-path run now gets *past* source time and config load (it will still fail later until 1b/1c land — that is expected; the assertion for 1a alone is "no `syntax error` and no `PREDICTION_LOG: No such file or directory`").

### 4.2 Batch 1b — literal-string & model-artifact (S-H1, R-C1)

**S-H1** — `connectivity_predict.sh:35`: `"MODEL_FILE"` → `"$MODEL_FILE"`.

**R-C1, writer side** (recommended design from the roadmap: persist + fallback):

- `R_files/ml_svm_nofs.R`: define `svm_rf_selected_features <- names(ml_dfm[, !names(ml_dfm) %in% c("sampleid", "y"), drop = FALSE])` near the top of the data section (after `ml_dfm` is read; nofs mode uses all features, so the implementer must confirm this matches the feature matrix actually handed to `rbioClass_svm` — check the training-subsetting code in the same file), and add `"svm_rf_selected_features"` to the save list at `:412-415`.
- `R_files/cv_ml_svm_nofs.R`: same definition + add to the save list at `:332-336`.
- Model RData contents change → README version-history entry (see §7).

**R-C1, prediction side** — `R_files/pred_classif.R`, after `raw_sample_dfm` is read and before the membership check at `:55`:

```r
if (!exists("svm_rf_selected_features")) {
  # legacy nofs models (pre-2026-12-15) do not persist the feature list;
  # nofs models use all features, so fall back to every non-id column.
  warning("svm_rf_selected_features not found in model; falling back to all input features (legacy model).", call. = FALSE)
  svm_rf_selected_features <- names(raw_sample_dfm)[names(raw_sample_dfm) != "sampleid"]
}
```

The fallback must print to **stderr** (base `warning` does) so it is visible in `PREDICTION_LOG`, and must not `cat` to stdout (stdout line 1 is parsed by the shell as `sampleid_pred`).

**R-C1, false-success fix** — in `predict_class.sh` and `connectivity_predict.sh`, immediately after each `r_var=\`Rscript ...\`` capture, grab `rf_status=${PIPESTATUS[0]}` (PIPESTATUS survives backtick assignments) and before any success banner assert:

- processing step (`pred_dat_process*.R`): exit 1 with a stderr message if `rf_status -ne 0` or `r_var` is empty (the existing `check_file` on `${MAT_FILENAME_WO_EXT}_2D.csv` stays as the second net);
- inference step (`pred_classif.R`): exit 1 if `rf_status -ne 0` or `sampleid_pred` is empty, **before** the "Pie charts..." echo. Keep the existing `feature_error` branch.

Do **not** fix S-M1/S-M2 check-before-assign here (Phase 3); the new exit-status guards make those dead branches harmless in the interim.

**Verify:** smoke P1, P2, P5.

### 4.3 Batch 1c — path resolution (R-H1), widest surface

Affected files: `ml_svm.R`, `ml_svm_nofs.R`, `cv_ml_svm.R`, `cv_ml_svm_nofs.R`, `univariate.R`, `univariate_2d.R`, `pred_dat_process.R`, `pred_dat_process_2d.R`, `pred_classif.R`.

**Fix pattern (minimal, per file):** before the `setwd(RES_OUT_DIR)` line, absolutize every path argument the script later uses:

```r
# absolutize before setwd: cwd changes below, so all repo-relative or
# OUT_DIR-relative args must be resolved while cwd is still the repo root
RES_OUT_DIR <- normalizePath(RES_OUT_DIR, mustWork = FALSE)
DAT_FILE    <- normalizePath(DAT_FILE, mustWork = FALSE)     # + MODEL_FILE in pred_classif.R
```

With `RES_OUT_DIR` absolute, every post-`setwd` use — `load_dat_process_config(RES_OUT_DIR, ...)` (`ml_svm.R:175`, `cv_ml_svm.R:142`, twins) and the `paste0(RES_OUT_DIR, "/", ...)` writes (`univariate.R:376`, `univariate_2d.R:358`, `pred_dat_process.R:89`, `pred_dat_process_2d.R:69`, `pred_classif.R:67`) — resolves correctly without rewriting those lines. Rewriting them to bare filenames is optional cosmetics; prefer not to, to keep the diff minimal.

**Required audit inside each touched file** (this is where regressions hide):

1. `grep -n "read\.csv\|readMat\|load(\|source(\|write" <file>` — every path must be either a bare filename (file created by an earlier step in the same `RES_OUT_DIR`, resolved via cwd after `setwd`) or covered by the normalization above.
2. `source("R_files/dat_transform.R")` calls sit *before* `setwd` (comments at `ml_svm.R:123` say so) — do not move them.
3. `pred_classif.R`: `MODEL_FILE` and `DAT_FILE` both need normalization; `RES_OUT_DIR` here is `${OUT_DIR}/PREDICTION`.
4. Confirm no script relies on `RES_OUT_DIR` being relative after `setwd` (e.g. echoing it into results files is fine; re-entering it as a path is only safe because it is absolute).

**Verify:** full smoke suite + `run_canaries.sh` + `run_canaries_conn.sh` (both must stay green — this batch touches training). One manual run with default `-o` from the repo root (gate clause: default `-o` flow, every stage) in a scratch copy of the repo, since default `-o .` writes `LOG/`, `OUTPUT/`, `PREDICTION/` into cwd.

### 4.4 Batch 1d — single-feature crash paths (R-H2, M-F7, + R-H3 per §3.1)

**R-H2** — `cv_ml_svm.R:147-152`, single-feature branch: add the four missing initializations, mirroring `ml_svm.R:198-202`:

```r
svm_nested_cv_fs <- NULL
rffs_nested_cv_auc <- NA
final_cv_auc <- NA
svm_m_training_svm_roc_auc <- NA
```

(Check the exact save list at `:627-634` for the full set; unlike the regular twin, this list has no `svm_m_test_svm_roc_auc`.)

**M-F7 / R-H6** — guard the FS-count plot in both twins so `NULL` never reaches the package:

- `ml_svm.R:749` and `cv_ml_svm.R:619`: wrap as `if (!is.null(svm_nested_cv_fs)) { rbioUtil_fscount_plot(...) }`. In single-feature mode there is nothing to plot; no replacement output needed. (Do not move the plot after `save()` — the guard is the smaller, clearer change.)

**R-H3 (§3.1)** — `cv_ml_svm.R`: initialize `dat_transform_param <- NULL` immediately before the `if (isTRUE(tr$minmax) || isTRUE(tr$zscore))` block (~`:248`) so the unconditional `save()` at `:627-634` never fails on it. `cv_ml_svm_nofs.R` half deferred to Phase 2 batch 2d.

Do not fix R-H5 here (§3.3). Do not fix R-L10 (missing newline in the `:150` warning cat) here — Phase 6.

**Verify:** smoke P4 (single-feature csv, FS mode, regular and `-x`).

## 5. Smoke harness and verification protocol

New file `data/leakage_canary/run_predict_smoke.sh`, following the existing `run()`/`set -e` conventions of `run_canaries.sh`. Usage: `bash data/leakage_canary/run_predict_smoke.sh [OUT_ROOT]`. Pre-created sub-dirs per scenario, matching canary convention.

| ID | Scenario | Asserts | Fails pre-fix because |
|---|---|---|---|
| P0 | `-o <fresh nonexistent dir>` on `predict_class.sh --help`-equivalent arg parse (or any early stage) | dir is created, run proceeds past config load | S-C2 syntax error; S-L10 fallback (§3.2) |
| P1 | regular FS train (`canary_group.csv`, `-c TC-HC`, `config_linear`) → `predict_class.sh` on a 3-row subset csv | both exit 0; `PREDICTION/data_subset.csv` + ≥1 pie-chart pdf exist; no "Pie charts" banner without files | R-H1 (default relative `-o` path), S-C1 |
| P2 | regular `-l` (nofs) train → predict with `nofs_*_final_svm_model.Rdata` | exit 0; `data_subset.csv` exists | R-C1 |
| P3 | `connectivity_ml.sh -l` on `canary_conn_transform.mat` → `connectivity_predict.sh` with a fresh `-o` | exit 0 end-to-end | S-C2, S-C1, S-H1 |
| P4 | single-feature csv (sampleid, groupid, y, **1 feature** — generate with a 5-line Rscript from `canary_group.csv`), FS mode: regular train and `-x` train | both complete; model RData written; no `fscount_plot` crash | R-H2, M-F7 |
| P5 | `predict_class.sh -b /nonexistent_model.Rdata` | exit ≠ 0; stderr has a real error; stdout does **not** contain "Pie charts" | R-C1 false-success |

P4's single-feature csv should be committed as `data/leakage_canary/canary_data/canary_single_feature.csv` (generated once by hand-checked Rscript, like the other canary data).

**Protocol per batch:**

1. Write/confirm the smoke assertions for that batch fail on current code (they already do; P1-P5 are red today).
2. Apply the batch's edits.
3. Run the smoke scenarios marked in §2; each must go green.
4. For 1c only: full `run_canaries.sh` + `run_canaries_conn.sh` green (incl. RG1-RG3).
5. Commit. No batch is committed with a red assertion; no assertion is weakened to pass.

## 6. Implementation prompt (handoff)

> **Task:** Execute Phase 1 of the classification bug-fix roadmap in `/Users/jingzhang/Documents/git_repo/git_nmt_commandline`. Follow `docs/sessions/session-20261215-phase1_prediction_path_fix_plan.md` exactly; that document (plus `docs/sessions/session-20261215-classification_bug_fix_roadmap.md` Phase 1 and the assessment's findings S-C2, S-C1, R-C1, S-H1, R-H1, R-H2, M-F7) is your complete spec. Read all three before editing.
>
> **Hard constraints:**
> - Scope is Phase 1 only. Do not fix R-H5, S-M1/S-M2, S-L9/L10 residue beyond the §3.2 Option A mkdir slice, R-H4, B-N3, or anything else the roadmap assigns to Phases 2-6. If you find a new blocker, stop and report it; do not expand scope.
> - In shell scripts remember the repo convention: `0` is true, `1` is false for all FLAG variables.
> - Minimal diffs. Do not refactor, re-quote, or re-format untouched lines.
> - Verification is mandatory after every batch (§5): the smoke assertions for that batch must pass, and for batch 1c both full canary suites (`run_canaries.sh`, `run_canaries_conn.sh`) must stay green. Never weaken an assertion to get a pass.
> - One commit per batch (1a, 1b, 1c, 1d) plus the harness commit, with messages naming the finding IDs fixed. Do not push.
> - Batch order is fixed: harness → 1a → 1b → 1c → 1d.
>
> **Batch contents (details in §4 of the plan doc):**
> - **1a (S-C2, S-C1):** remove the space after the backslash at `scripts/pred_config_init.sh:18`; add `APP_NAME="connectivity_predict.sh"` to `connectivity_predict.sh`; create `PREDICTION/`+`PREDICTION_LOG/` in `scripts/sys_check.sh` guarded on the two pred APP_NAMEs; per §3.2 Option A change the `-o` nonexistent-dir fallback to `mkdir -p` in all four sys_init files.
> - **1b (S-H1, R-C1):** `connectivity_predict.sh:35` `"MODEL_FILE"` → `"$MODEL_FILE"`; both nofs writers define and save `svm_rf_selected_features` (all non-id, non-y feature names — confirm against the matrix actually trained on); `pred_classif.R` falls back to all non-id columns with a stderr `warning()` for legacy models when the field is absent; both pred shells capture `PIPESTATUS[0]` after each R call and exit 1 with a stderr error when the status is nonzero or the captured stdout is empty, before any success banner.
> - **1c (R-H1):** in all nine R files listed in §4.3, `normalizePath(..., mustWork=FALSE)` `RES_OUT_DIR`, `DAT_FILE` (and `MODEL_FILE` in `pred_classif.R`) *before* `setwd`; run the per-file path audit (read.csv/load/source/write call inventory) from §4.3; leave `source("R_files/dat_transform.R")` calls before `setwd` where they are.
> - **1d (R-H2, M-F7, R-H3-partial):** `cv_ml_svm.R` single-feature branch gains the four inits from `ml_svm.R:198-202`; both `rbioUtil_fscount_plot` call sites (`ml_svm.R:749`, `cv_ml_svm.R:619`) get an `if (!is.null(svm_nested_cv_fs))` guard; `cv_ml_svm.R` pre-initializes `dat_transform_param <- NULL` before the conditional transform block.
>
> **Deliverables:** the five commits; `data/leakage_canary/run_predict_smoke.sh` + `canary_single_feature.csv`; a session addendum at the bottom of this file recording: per-batch verification output (pass/fail lines), any deviation from this plan with justification, and the README version-history bullet text drafted per §7. Report anything in §3.2/§3.1 you could not execute as specified instead of improvising.

## 7. Post-execution bookkeeping

- **README version history:** one dated entry `A.A.A-20261215` (or fold into the next release entry) covering: prediction pipelines runnable end-to-end (S-C2/S-C1/S-H1); `-l` models now persist `svm_rf_selected_features` — *model RData contents changed; legacy nofs models are handled by a warned fallback* (R-C1); absolute-path resolution before `setwd` (R-H1); single-feature CV-only and regular FS runs complete (R-H2, M-F7); `-o` now creates missing directories (S-L10 slice, per §3.2).
- **Canary registry:** add `run_predict_smoke.sh` to the verification docs that reference `run_canaries.sh`.
- **Session notes:** append the verification addendum (per the prompt's deliverables); reference this file from the roadmap's Phase 1 section as the detailed plan.
- **Not tracked in README version history:** this session file and the roadmap/assessment (per the session-notes convention in AGENTS.md).

## 8. Out-of-scope reminders (do not touch in Phase 1)

R-H5 (Phase 2/2f, despite adjacency), S-M9 sentinel channel (2c), R-H4/B-N3/R-M3/M-F8 (2d), S-M1/S-M2 check-before-assign and help-file swap (3a), S-L10's stdout-warning and OFLAG aspects (Phase 4/6), R-H3's `cv_ml_svm_nofs.R` half (2d).
---

## 9. Execution addendum (2026-12-16)

Execution of §6 by the debugging agent, 2026-12-15/16. All batches executed in order; per-batch verification below. Deviations from this plan are numbered D1-D8 and collected in §9.6; new unassigned findings in §9.7.

### 9.1 Step 0 — smoke harness

- `data/leakage_canary/run_predict_smoke.sh` (P0-P5) + `canary_data/canary_single_feature.csv` (subjectid/groupid/F_sig subset of canary_group.csv, generated and hand-checked via Rscript) created. Both left UNTRACKED per D1.
- Red baseline (pre-fix, scenarios P1 P2 P4 P5 P0; P3 excluded to avoid racing the conn suite's .mat regeneration): **P1 FAIL** (R-H1 confirmed: `cannot open file './OUTPUT/canary_group_2D.csv'` after `setwd`), **P2 FAIL** (S-C1/S-C2 mask R-C1: `PREDICTION_LOG: No such file or directory`), **P4 FAIL** (new blocker N5 below: `replacement has length zero` in `input_dat_process_2d.R:66`), **P0 FAIL** (no model because P1 train failed), **P5 PASS-accidental** (S-C2 killed the run before the false-success path was reachable; P5 was re-specified in 1b, see D4).

### 9.2 Batch 1a — commit 7efb90c

- S-C2: space after the backslash removed at `scripts/pred_config_init.sh:18` (`bash -n` now clean).
- S-C1: `PREDICTION/`+`PREDICTION_LOG/` creation in `scripts/sys_check.sh` guarded on the two pred APP_NAMEs; `APP_NAME="connectivity_predict.sh"` added.
- §3.2 Option A: `-o` nonexistent-dir fallback replaced with `mkdir -p` + one-line stderr note in all four sys_init files.
- Verify: `bash -n` clean on all 8 touched shell files; functional predict run: fresh `-o` created, both PREDICTION dirs created, `_2D.csv` written, zero `syntax error` / `PREDICTION_LOG: No such file` occurrences. The run then exhibited the expected interim false-success banner (R-C1, fixed in 1b).

### 9.3 Batch 1b — commit ae09b68

- S-H1: `"MODEL_FILE"` → `"$MODEL_FILE"` in `connectivity_predict.sh`.
- R-C1 writers: `svm_rf_selected_features` defined (all non-id, non-y feature names — confirmed against the matrices actually trained on: `training[, -1]` in `ml_svm_nofs.R`, `final_svm_data[, -1]` in `cv_ml_svm_nofs.R`) and added to both save lists.
- R-C1 prediction side: warned fallback in `pred_classif.R` exactly per §4.2 (base `warning()` → stderr; stdout line 1 untouched).
- R-C1 false-success: both pred shells capture the R exit status around each `Rscript | tee` call and exit 1 with a stderr error on nonzero status or empty captured stdout, before any success banner (processing + inference steps, both scripts). Mechanism per D2.
- Verify: `bash -n` + R parse clean; **P2 PASS** (model persists the 18-feature list; prediction used it — zero fallback warnings); legacy model (field removed) → warned fallback → success (data_subset.csv + 3 pie PDFs); **P5a/P5b PASS** (nonexistent path and svm_m-removed model: exit 1, real error, no banner); conn predict end-to-end PASS (rc=0, data_subset.csv, 160 pie charts) with a unique-id annotation (D6/N2).

### 9.4 Batch 1c — R-H1 (commit pending conn gate; see §9.5)

- All nine §4.3 files + **two additions** (`plsda_val_svm.R`, `cv_plsda_val_svm.R`, per D3): `normalizePath(..., mustWork = FALSE)` of `RES_OUT_DIR` + every path read after `setwd` (`DAT_FILE`, `NODE_FILE` in univariate.R, `MAT_FILE`/`ANNOT_FILE` in pred_dat_process.R, `CSV_2D_FILE` in pred_dat_process_2d.R, `MODEL_FILE` in pred_classif.R and both plsda files) before `setwd`. `source("R_files/dat_transform.R")` calls left before `setwd`. `MODEL_FILE` loads before `setwd` in the two pred_dat_process scripts were left as-is (used before the cwd change).
- Path audit (§4.3 item 1) run per file: every `read.csv`/`readMat`/`load` argument is a normalized variable or a bare filename created in `RES_OUT_DIR` by an earlier step; every `write.csv`/`paste0(RES_OUT_DIR, ...)` resolves against the absolute dir.
- D3 discovery: P1 (default `-o`) failed first at the PLS-DA validation stage (`readChar: cannot open the connection` — `plsda_val_svm.R` has the same setwd pattern but was missing from the §4.3 list; the roadmap's "whole RES_OUT_DIR family" wording covers it). Same one-pattern fix applied to both plsda validation files.
- Verify: R parse clean on all 11 files; smoke **P1 PASS** (after harness assertion fix D7), **P2 PASS**, **P3 PASS**, **P5 PASS**, **P0 PASS**; class canary suite `run_canaries.sh` **exit 0, all 8 entries green, numbers bit-identical to the pre-edit baseline** (RG RMSE 1.1603/1.1110/1.2044; U1 nested-CV AUC 0.65; U1 final-CV AUC 0.9328); conn suite G1+T1 green on 1c code, T2/U1/U2 re-run on a frozen copy (D8): **all green** (T2/U1/U2 exit 0; transform-fit verifications 480 PASS / 0 FAIL — T1 training-only fit PASS, T2 whole-dataset fit PASS; final-CV AUC T2 0.742, U1 0.711, U2 0.730). Committed as `d84377b` (2026-12-17).

### 9.5 Batch 1d — R-H2, M-F7, R-H3-partial (+ approved additions, commit pending)

- R-H2: `cv_ml_svm.R` single-feature branch gains the four inits (`svm_nested_cv_fs <- NULL`, `rffs_nested_cv_auc/final_cv_auc/svm_m_training_svm_roc_auc <- NA`), mirroring `ml_svm.R`; cv save list confirmed to lack `svm_m_test_svm_roc_auc`.
- M-F7/R-H6: `if (!is.null(svm_nested_cv_fs))` guard around `rbioUtil_fscount_plot` in both twins.
- R-H3 (§3.1): `dat_transform_param <- NULL` pre-init before the conditional transform block in `cv_ml_svm.R`; `cv_ml_svm_nofs.R` half left for Phase 2 batch 2d.
- Approved additions (maintainer nod during this session, same mandate as §3.1/§3.2 — gate (d) blockers found by P4 verification):
  - N5 fix: `input_dat_process_2d.R` single-column drops — `feat_cols` + `drop = FALSE` at the data.frame/names lines and `feature_dat <- raw_sample_dfm[, -c(1:2), drop = FALSE]`.
  - N6 fix: `ml_svm.R:340` bare `SVM_PERM_METHOD` → `CONFIG_LIST$SVM_PERM_METHOD` (mirrors `cv_ml_svm.R:311`; the bare reference crashes EVERY regular single-feature run because `&&` evaluates the right side when the left is TRUE).
  - N7 fix: `ml_svm.R` training-data hcluster block (the one with no tryCatch; the cv twin guards its single block, which is why `-x` survived) wrapped in the all-data block's tryCatch+sink pattern; single-feature `svm_training[, -1]` drops to a vector → 0-row `genes` → `rbioarray_hcluster` error. Multi-feature behavior unchanged on success (the handler cats go to the results txt inside the sink, matching the existing guarded block).
- R-H5 deliberately NOT fixed (§3.3): `ml_svm.R:194`/`cv_ml_svm.R:151` still keep `sampleid` in the persisted single-feature list — known adjacent defect, Phase 2 batch 2f.
- Verify: R parse clean; **P4 PASS** (regular + `-x` single-feature FS: SVM and PLS-DA model RData written; both hcluster failures logged as "skipped" in the results txt; no fscount crash); targeted R-H3 check (`-x`, `minmax_norm=FALSE` + `zscore_standardization=FALSE`): model saved with `dat_transform_param = NULL`; **P1 re-run on 1d code PASS** (multi-feature regular-FS regression guard, since no canary covers that path).

### 9.6 Deviations from the plan

- **D1:** `data/` is gitignored (`.gitignore:2`; the existing canary suite is untracked too). The plan's step-0 "commit" therefore became "create, keep untracked, consistent with the existing suite". No force-add.
- **D2:** §4.2's `PIPESTATUS[0]` after a backtick capture is invalid: verified on bash 3.2.57 and 5.3.20 that PIPESTATUS after a command substitution is always `[0]` (the substitution runs in a subshell). Used `set -o pipefail` … `rc=$?` … `set +o pipefail` around each capture instead (verified rc propagation on both bashes). Without this the guard would have been dead code.
- **D3:** 1c file list extended from 9 to 11 files (`plsda_val_svm.R`, `cv_plsda_val_svm.R`): discovered via P1's default-`-o` failure; covered by the roadmap's "whole RES_OUT_DIR family" wording; same mechanical fix.
- **D4:** P5 re-specified: the plan's `-b /nonexistent_model.Rdata` variant is caught by sys_init's `-b` existence check (passes even pre-fix), and the legacy field-removed model SUCCEEDS post-1b by design (warned fallback). P5 is now P5a (nonexistent path — roadmap gate clause (e)) + P5b (loadable model with `svm_m` removed — a true inference-step crash, the actual false-success-guard regression test).
- **D5:** P0's hard assertions kept per §4.1/§5 but P0 depends on P1's model; the harness runs scenarios in dependency order (P1 P2 P3 P4 P5 P0) in "all" mode.
- **D6:** the harness prediction subset (`p1_subset3.csv`) must (a) drop the groupid column (N1) and (b) use distinct subjectids (`rownames<-` rejects duplicates; N2). Both documented in the harness comments.
- **D7:** harness P1 assertion bug fixed (`subset3_2D.csv` → `p1_subset3_2D.csv`); the underlying run was already green.
- **D8:** the post-1c conn suite hit a 10h wall mid-T2 (conn `-l -x` with permutations is intrinsically slow; G1 ~1h, T1 ~1.4h on this machine). G1/T1 are green ON the 1c code; T2/U1/U2 + the suite's transform-fit verifications were re-run from a frozen rsync copy of the exact 1c tree (so batch 1d could proceed in parallel without contaminating the gate). Result: T2/U1/U2 exit 0, 480 transform-verification PASS / 0 FAIL, both fit-semantics RESULT lines PASS. Gate satisfied; 1c committed 2026-12-17 (`d84377b`).

### 9.7 New unassigned findings (roadmap backlog candidates)

- **N1:** `pred_dat_process_2d.R` treats every non-sampleid column of the `-i` CSV as a feature; a character column (e.g. a training-format CSV with `groupid`) crashes `apply_dat_transform` (`as.matrix` coerces all columns to character → `non-numeric argument to binary operator`). No input validation. Suggested home: Phase 3b (pred R transform enforcement).
- **N2:** `pred_classif.R` crashes on duplicate sampleids in prediction input (`duplicate 'row.names' are not allowed`) although training is group-aware; the conn canary annotation (40 subjects × 4 slices) triggers it. Suggested home: Phase 3 (pred correctness) or a documented limitation.
- **N3:** single-feature datasets: `univariate_2d.R`'s `rbioarray_hcluster`/`heatmap.2` calls error (`x must have at least 2 rows and 2 columns`); the shell's stage flow tolerates the crash (no exit-status check — S-M9 family) so runs complete, but single-feature runs silently lack the univariate heatmaps. Not required by P4's plan assertions; left unfixed. (`univariate.R` conn twin likely shares the pattern — unverified.)
- **N4:** `input_dat_process_2d.R:94` (`raw_sample_dfm_output[new_group_order, ]`) drops to a vector for a 1-row dataset (theoretical; not exercised by any canary).
- **N5/N6/N7** were fixed inside 1d (see §9.5) — recorded here so the assessment can be amended rather than re-discovered.
- Process note: `train_class.sh`/`connectivity_ml.sh` stage flow has no R exit-status checks between stages (a crashed stage does not stop the run; S-M9/S-M1 family, Phase 2c/3) — this is what let N3 pass silently and made the P4 red baseline surface bugs one stage at a time.

### 9.8 README version-history bullet (drafted per §7)

Entry `0.5.3-20261217` added to README.md (Prediction module updates / SVM module updates / Other), covering: prediction pipelines runnable end-to-end (S-C2/S-C1/S-H1); `-l` models persist `svm_rf_selected_features` with a warned legacy fallback + false-success guards (R-C1); absolute-path resolution before `setwd` across the 11-file RES_OUT_DIR family (R-H1); single-feature FS runs complete in regular and CV-only mode (R-H2, M-F7/R-H6, R-H3 partial, N5-N7); `-o` creates missing directories (S-L10 slice). Session files and this addendum are not tracked in the README version history, per convention.
