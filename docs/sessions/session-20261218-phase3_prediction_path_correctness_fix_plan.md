# Session 2026-12-18 — Phase 3 detailed execution plan: prediction-path correctness and UX

## Metadata

- **Date:** 2026-12-18
- **Input:** `docs/sessions/session-20261215-classification_bug_fix_roadmap.md` (Phase 3) + `docs/sessions/session-20261215-classification_bug_assessment.md` (findings S-H2, S-M1, S-M2, S-L2, S-L4, S-M8, M-F10, R-M14, R-M11, M-F5/R-M10, R-L1/B-N4).
- **Nature:** detailed execution plan + implementation prompt (handoff), per the repo's plan convention (Phase 2 precedent: `session-20261217-phase2_silent_correctness_fix_plan.md`).
- **Phase 3 goal per the roadmap:** prediction is not just alive (Phase 1, merged) but *right and diagnosable*: features matched by model order, transform provenance enforced, merge/exit status honest, mandatory args validated, help text truthful.
- **Precondition check (2026-12-18):** Phase 1 merged (`7efb90c`..`c5fb512`), Phase 2 merged (`70517f4`..`ab5cf2c`), plus the 2026-12-18 package-followups/D4 re-gate session (`session-20261218-phase2_package_followups_verification_and_d4_retirement.md`) whose changes are **uncommitted** in the working tree (see §3 step "pre"). All line anchors below were re-verified against `ab5cf2c` + the uncommitted D4 re-gate diff; if the tree moves, re-locate by content, never edit blind.
- **Maintainer decisions taken 2026-12-18 (via orchestrator question):** 3b behavior = warn + explicit opt-out flag; M-F5 knob = **remove**; precondition = commit the pending D4 re-gate tree first. Recorded as D1-D3 in §2.

## 1. Assessment of the Phase 3 roadmap

The roadmap's Phase 3 structure (batches 3a-3d, file-centric, acceptance-gated) is sound. Re-verification on 2026-12-18 confirms every target is still present post-Phase 1/2, settles the one suspicion the roadmap deferred (R-M11), and surfaces one new latent defect in the same code line (N-P3-1).

### 1.1 Confirmed still present (direct read at `ab5cf2c`)

- **3a (S-M1):** `predict_class.sh:50-56` tests `$nsamples_to_pred` **before** the assignment at `:57`; the `none_existent`/`unequal_length` branches are dead. A wrong `-s` column fails later as the generic `check_file` message instead of the specific banner.
- **3a (S-M2, ordering):** `connectivity_predict.sh:50-58` tests **and echoes** `$mat_dim` before the assignments at `:59-60`; the `else` branch echoes the pre-assignment (empty) value.
- **3a (S-M2, help swap):** `src/help_var_pred_class_2d` (sourced by `predict_class.sh:13`) documents `./connectivity_predict.sh`, `-i .mat`, and `-a` — i.e. the connectivity flow; `src/help_var_pred_class_conn` (sourced by `connectivity_predict.sh:13`) documents the 2D CSV flow and omits `-a`. The two files' contents are swapped relative to their names and sourcing scripts. `predict_class.sh -a` → "Invalid option" (`getopts ":p:i:s:b:m:o:"`).
- **3a (S-H2):** `scripts/sys_init_pred_class_conn.sh` initializes only `IFLAG/SFLAG/BFLAG` (`:22-24`); `AFLAG=0` is set in the `a)` branch (`:106`) but never initialized, and `mand_flag_check "IFLAG:-i" "SFLAG:-s" "BFLAG:-b"` (`:182`) omits it. Omitting `-a` passes `""` into `pred_dat_process.R` → opaque deep R failure.
- **3a (S-L2):** `-b` error messages say `-l` and contain typo "SMV": `sys_init_pred_class_2d.sh:100,106`; `sys_init_pred_class_conn.sh:121,127`.
- **3a/3d (S-L4):** `-p` unvalidated in both pred sys_init files (`CORES=$OPTARG`, 2d `:63-66`, conn `:63-66`); `-p abc` → NA in R (`pred_classif.R:34` `as.numeric`), `-p 0` reaches `makeCluster(0)` territory (R-side clamping at `pred_classif.R:35-38` only handles cores > detectCores).
- **3d (S-M8):** `src/utils:292-317` — `merge_rdata` never checks the inline `Rscript` exit status; prints "Done!" unconditionally. On merge failure the model lacks `DAT_PROCESS_CONFIG`/`dat_transform_param` and the pred scripts then mis-handle it (3b), so one silent failure cascades into silently wrong predictions.
- **3b (M-F10):** `pred_dat_process.R:86` / `pred_dat_process_2d.R:65`: `if (exists("dat_transform_param") && !is.null(...))` with **no else branch** → missing param silently skips the transform → untransformed prediction against a transform-trained model, wrong probabilities, no error.
- **3b (R-M14):** `pred_dat_process.R:30-31` / `pred_dat_process_2d.R:28-29` dereference `DAT_PROCESS_CONFIG$MINMAX_NORM/ZSCORE_STAND` unconditionally after `load(MODEL_FILE)`; the values are never used (dead reads). Models not produced through the training shells (legacy, manual merges, plsda models) die at this dereference with a load-time error. The intended flag-vs-param cross-check was never implemented.
- **3d (R-L1/B-N4):** `input_dat_process_2d.R:59-61` cats `contrast_none_existent` **without `quit()`**; the conn twin (`input_dat_process.R:75-78`) has the `quit()`. Because R keeps running and prints more stdout, the shell's first-line sentinel check (`train_class.sh:53`, exact match on `group_summary`) can miss the sentinel, and the pipeline continues into downstream errors far from the cause (assessment §9.3 B-N4 note). **Roadmap filing correction:** the roadmap lists R-L1 under batch 3d's pred-script file set; the actual file is the training-side `input_dat_process_2d.R`. Kept in 3d (it is exit-status/sentinel discipline), file list corrected here.
- **3e (M-F5/R-M10, knob):** `pred_classif.R:29` parses `NEWDATA_CENTER_SCALE <- eval(parse(text = args[4]))`, never references it; both pred shells pass `"$newdata_centre_scale"` (`predict_class.sh:84`, `connectivity_predict.sh:88`); `pred_config_init.sh` defaults/echoes/completeness-checks it (`:19,:32,:49`); `config_file_templates/config_template_for_pred_classification:12` sets it. Quarantined to Phase 5 by the roadmap, but the roadmap's own execution table says Phase 5 "blocks 3b" and the maintainer approved removal up front (D2) — it lands here as batch 3e.

### 1.2 Suspicion resolved: R-M11 (feature order) — CONFIRMED, fix required

Read the **installed** `rbioClass_svm_predict` (deparse, 2026-12-18): it validates only `ncol(newdata) != ncol(object$inputX)`, converts a data.frame via `as.matrix()` (dropping names), and feeds the matrix positionally to `predict()`. There is **no name matching anywhere** in the path. `pred_classif.R:72` subsets with `raw_sample_dfm[, names(raw_sample_dfm) %in% svm_rf_selected_features]`, which preserves **CSV column order** → a permuted-column input CSV feeds features in the wrong order and yields wrong probabilities with no error. The roadmap's acceptance gate ("permuted-column CSV yields identical probabilities") is therefore a real red→green target, not a formality.

### 1.3 New finding recorded during this assessment (addendum to the assessment per roadmap rule)

- **N-P3-1 (Medium, latent, found while verifying R-M11) — `pred_classif.R:72` subset has no `drop = FALSE`.** For a single-feature model, `x` becomes a plain vector; `rownames(x) <- ...` (`:73`) then errors, and even past that `x[i, ]` (`:86/:88`) fails with "incorrect number of dimensions". Single-feature models trained in FS mode (valid since Phase 1's R-H2/M-F7 fixes) therefore cannot be used for prediction. The 3c reindex fix (`raw_sample_dfm[, svm_rf_selected_features, drop = FALSE]`) resolves this as a side effect; a canary assertion covers it.
- Note (not new, carried for scope clarity): repeated sampleids in a prediction batch break `rownames(x) <- sampleid` uniqueness; recorded as an unassigned defect in the Phase 1 addendum; **out of Phase 3 scope**.

## 2. Decisions locked by this plan (roadmap left these open; D1-D3 maintainer-signed 2026-12-18)

| # | Question | Decision | Rationale |
|---|---|---|---|
| D1 | 3b behavior when the model RData lacks `dat_transform_param` (M-F10/R-M14) | **Warn + explicit opt-out**, implemented as a 4-row decision table (§4.4): param present → apply (unchanged); param absent + config present + a transform flag TRUE → **error** (provenance conflict) unless the new opt-out is set; param absent + config present + both flags FALSE → info note + proceed (a legitimately untransformed model — the cv scripts persist `dat_transform_param = NULL` in that case, `cv_ml_svm.R:271,158`); config absent entirely → **error** (provenance unverifiable) unless opt-out. Opt-out prints a loud warning to stderr **and** the processing log, and names the model file. | Maintainer-signed. Silent skip is the current wrong-numbers path; a blanket hard error would break legitimately untransformed models (flags FALSE/FALSE) and legacy models users knowingly run; the opt-out keeps those usable while making every non-standard path deliberate and logged. |
| D2 | M-F5/R-M10 `newdata_centre_scale` knob | **Remove the knob.** Delete it from `pred_config_init.sh` (completeness check, default, echo), both pred shells' Rscript arg lists, `pred_classif.R` (parse + arg renumber), and `config_file_templates/config_template_for_pred_classification`. Do **not** pass `center.scale.newdata` explicitly — the RBioFS default `TRUE` (always re-center with training params, statistically correct) stays; add a one-line comment in `pred_classif.R` saying so. | Maintainer-signed. Wiring it with config default FALSE would silently change every default prediction's numbers; documenting an inert knob keeps a misleading surface. Removal changes no behavior. Old user pred-configs that still set `newdata_centre_scale` keep sourcing fine (extra variable, ignored) — record in session notes. |
| D3 | Precondition: the uncommitted D4 re-gate working tree | Commit it **first**, as its own commit, before any Phase 3 work. Stage only the files the 2026-12-18 session lists (`R_files/ml_svm.R`, `ml_svm_nofs.R`, `cv_ml_svm.R`, `cv_ml_svm_nofs.R`, `README.md`, `docs/sessions/session-20261217-phase2_execution_summary.md`, the new session file). **Do not stage `docs/dev_prompts.md`** (the user's pre-existing edit, explicitly left untouched by that session). | Maintainer-signed. Keeps Phase 3 commits clean and honest about authorship. |
| D4 | S-L4 (`-p` validation) batch placement | Lands in **3a**, not 3d as the roadmap table says: the code lives in the two `sys_init_pred_class_*.sh` files that 3a already reads; 3d's file set (`src/utils`, pred shells) would force a second read of nothing. Recorded as a roadmap deviation. | File-batching principle (roadmap principle 3). |
| D5 | Opt-out config variable | New pred-config variable `allow_untransformed_pred`, default `FALSE`, validated in `pred_config_init.sh`'s completeness check, echoed with the other settings, added to `config_file_templates/config_template_for_pred_classification`, and passed as an extra trailing arg to both `pred_dat_process*.R` calls. Pred flow only; training configs unaffected. | Keeps the decision surface in the config file users already edit for prediction; explicit naming so the warning text can point at the exact variable. |
| D6 | Canary placement | New prediction canaries extend **`data/leakage_canary/run_predict_smoke.sh`** (the Phase 1 prediction smoke suite, scenarios P0-P5) as PC1-PC6, not `run_canaries.sh` (which is the training/leakage suite). Same red-baseline-first protocol. | The targets are prediction-path behaviors; the smoke harness already has the model dependencies (P1/P2 models) and verdict-collection structure. |
| D7 | R-M11 fix shape | Reindex explicitly: `x <- raw_sample_dfm[, svm_rf_selected_features, drop = FALSE]` after the existing membership check; the `drop = FALSE` also fixes N-P3-1. Fix-time verification: confirm each model writer persists `svm_rf_selected_features` in the **same order** it used to build the model matrix (so list order == `inputX` column order) — read the four writers' save-list construction before committing. | Name-matching does not exist package-side (§1.2); the membership check must stay first so unknown-feature inputs still get `feature_error`. |

## 3. Execution order and commit map

Ordering rationale: precondition commit first (D3); canary harness next (red baselines); then the small shell-hygiene batch; then the two `pred_classif.R` batches back-to-back (3c reindex, then 3e knob removal renumbers its args — doing 3e second avoids touching the same file twice in one pass); then 3b (adds config surface + one shell arg); then 3d (shared utils + training-side sentinel).

| Step | Batch | Findings | Files | Commit |
|---|---|---|---|---|
| pre | — | — | per D3 staging list | `fix(perm): group-aware perm warnings re-gated on RBioFS >= 0.8.4.20261218 (D4 retirement)` — or reuse the message the 2026-12-18 session would have used |
| 0 | Canary harness | — | `data/leakage_canary/run_predict_smoke.sh` | `test(canary): Phase 3 red-baseline entries (PC1-PC6)` |
| 1 | 3a | S-M1, S-M2, S-H2, S-L2, S-L4 | `predict_class.sh`, `connectivity_predict.sh`, `scripts/sys_init_pred_class_2d.sh`, `scripts/sys_init_pred_class_conn.sh`, `src/help_var_pred_class_2d`, `src/help_var_pred_class_conn` | `fix(pred-shell): sentinel ordering, help parity, mandatory -a, -p validation, message typos` |
| 2 | 3c | R-M11 (+N-P3-1) | `R_files/pred_classif.R` | `fix(pred): reindex newdata by model feature order (drop=FALSE)` |
| 3 | 3e | M-F5/R-M10 | `R_files/pred_classif.R`, `predict_class.sh`, `connectivity_predict.sh`, `scripts/pred_config_init.sh`, `config_file_templates/config_template_for_pred_classification` | `fix(pred-config): remove inert newdata_centre_scale knob` |
| 4 | 3b | M-F10, R-M14 | `R_files/pred_dat_process.R`, `R_files/pred_dat_process_2d.R`, `predict_class.sh`, `connectivity_predict.sh`, `scripts/pred_config_init.sh`, `config_file_templates/config_template_for_pred_classification` | `fix(pred-transform): enforce transform provenance with allow_untransformed_pred opt-out` |
| 5 | 3d | S-M8, R-L1 | `src/utils`, `R_files/input_dat_process_2d.R` | `fix(utils): merge_rdata exit status; contrast sentinel quits` |

One commit per step; messages name the finding IDs. Do not push. Delegation (roadmap principle 6): the orchestrator may run steps 0-5 as sequential subagent invocations to keep context small; each subagent gets §9's prompt scoped to its step plus pointers to this document. A single implementer working the steps in order is equally valid.

## 4. Batch details (anchors at `ab5cf2c`; re-locate if the tree moved)

### 4.1 Step 0 — canary harness PC1-PC6 (red baseline first)

Extend `data/leakage_canary/run_predict_smoke.sh` with six scenarios (designs in §5), appended to the driver order: `ORDER="P1 P2 P3 P4 P5 P0 PC1 PC2 PC3 PC4 PC5 PC6"` (PC1/PC2/PC4 depend on P1/P2 artifacts; PC3/PC5/PC6 are standalone and fast). Each new entry must be **red on the current tree** before its fix commit; record every red baseline in the §10 addendum. Runtime budget: no new training runs except PC6 (fails at input processing, seconds); PC3/PC4/PC5 exit in the shell layer before any R work.

### 4.2 Batch 3a — pred shell hygiene (S-M1, S-M2, S-H2, S-L2, S-L4)

**Sentinel ordering (S-M1/S-M2):**

- `predict_class.sh`: move the assignment `nsamples_to_pred=\`echo "${r_var[@]}" | sed -n "1p"\`` (currently `:57`) to **immediately after** the R-C1 empty-stdout guard (after `:49`), **before** the `none_existent`/`unequal_length` if/elif block (`:50-56`). Do not otherwise reorder. Mirror the comment style already used.
- `connectivity_predict.sh`: move both assignments (`mat_dim` line 1p, `nsamples_to_pred` line 2p, currently `:59-60`) above the `mat_dim` if/elif/else block (`:50-58`), so the `else` echoes the **assigned** value.

**Help parity (S-M2):** rewrite the two help files so each matches the script that sources it (keep the filenames; the sourcing lines are correct):

- `src/help_var_pred_class_2d` (sourced by `predict_class.sh`): 2D CSV flow — `Format: $APP_NAME <INPUTS> [OPTIONS]` (replace the literal `./connectivity_predict.sh`), `-i <file>: Input 2D CSV file`, `-s <string>` from the `-i` file (fix typo "inpout"), `-b <file>` .RData model, options `-m/-o/-p`. **No `-a`, no `.mat`.**
- `src/help_var_pred_class_conn` (sourced by `connectivity_predict.sh`): conn flow — `$APP_NAME` format line, `-i <file>: Input .mat file (3 dimensions, e.g. MxNx1)`, `-a <file>: Sample annotation file ... .csv`, `-s`, `-b`, options `-m/-o/-p`.
- Keep the existing header comments/structure of each file; this is a content swap + correction, not a rewrite.

**Mandatory `-a` (S-H2):** in `scripts/sys_init_pred_class_conn.sh`: initialize `AFLAG=1  # mandatory flag` next to `IFLAG/SFLAG/BFLAG` (`:22-24`), and extend the final check to `mand_flag_check "IFLAG:-i" "SFLAG:-s" "AFLAG:-a" "BFLAG:-b"` (`:182`). The `a)` branch already sets `AFLAG=0` (`:106`) — give the dead variable its purpose.

**Message typos (S-L2):** in both `sys_init_pred_class_*.sh` `b)` branches: `-l SVM model file not found` → `-b SVM model file not found` (2d `:100`, conn `:121`); `-l SMV model file needs to be .Rdata format` → `-b SVM model file ...` (2d `:106`, conn `:127`).

**`-p` validation (S-L4, D4):** in both sys_init files' `p)` branch, before `PSETTING=TRUE; CORES=$OPTARG`:

```bash
if ! [[ "$OPTARG" =~ ^[1-9][0-9]*$ ]]; then
    echo -e "${COLOUR_RED}\nERROR: -p requires a positive integer (number of cores).${NO_COLOUR}\n" >&2
    exit 1
fi
```

Do not add an upper-bound check here; `pred_classif.R:35-38` already clamps to `detectCores() - 1`. The same unvalidated pattern exists in the four training sys_init files — **out of scope** (Phase 6/low batch); record in the addendum.

**Verify:** `bash -n` on both pred shells + both sys_init files; `predict_class.sh -h` and `connectivity_predict.sh -h` output matches each script's real getopts string; wrong-column trigger `predict_class.sh -i <subset> -s wrong_column -b <P1 model>` now prints the specific "-s or variable not found" banner (red before: generic `check_file` failure).

### 4.3 Batch 3c — feature order (R-M11, N-P3-1)

`R_files/pred_classif.R:72`, inside the `else` of the existing membership check:

```r
# reindex by the model's persisted feature list: rbioClass_svm_predict feeds
# newdata positionally (ncol check only, no name matching), so CSV column
# order must not leak into the model matrix. drop=FALSE keeps single-feature
# models a data.frame (N-P3-1).
x <- raw_sample_dfm[, svm_rf_selected_features, drop = FALSE]
```

- Keep the membership check at `:68` and the legacy fallback at `:60-65` untouched (the fallback list is built from `names(raw_sample_dfm)`, so reindexing by it is order-neutral).
- **Fix-time verification (D7):** confirm the four writers persist `svm_rf_selected_features` in model-matrix column order (`ml_svm.R`, `cv_ml_svm.R`, `ml_svm_nofs.R:141`, `cv_ml_svm_nofs.R:140` save-list construction). If any writer's list order diverges from its `inputX` order, stop and report.
- Everything downstream (`rownames(x)`, `data_subset`, the foreach loops) is unchanged.

**Verify:** PC1 (red before: permuted-column input yields a permuted `data_subset.csv`; green after: byte-identical `data_subset.csv` columns/values to the original-order run — identical feature matrix ⇒ identical probabilities by construction, so the file-level assertion is sufficient); single-feature predict via the N-P3-1 assertion in PC1b (below).

### 4.4 Batch 3e — remove the inert knob (M-F5/R-M10, D2)

1. `R_files/pred_classif.R`: delete the `NEWDATA_CENTER_SCALE` parse (`:29`) and **renumber args**: `PROBABILITY_METHOD <- args[4]` (was 5), `PSETTING <- eval(parse(text = args[5]))` (was 6), `CORES <- as.numeric(args[6])` (was 7), `CPU_CLUSTER <- args[7]` (was 8), `PIE_WIDTH <- as.numeric(args[8])` (was 9), `PIE_HEIGHT <- as.numeric(args[9])` (was 10). Update the section comment. Add one comment line where the predict calls are: re-centering with training params is always applied by `rbioClass_svm_predict`'s `center.scale.newdata = TRUE` default (the removed knob never worked).
2. `predict_class.sh:82-88` and `connectivity_predict.sh:86-92`: delete the `"$newdata_centre_scale"` argument from the `pred_classif.R` Rscript call (remaining args keep their relative order).
3. `scripts/pred_config_init.sh`: remove `newdata_centre_scale` from the completeness check (`:19`), the defaults block (`:32`), and the echo block (`:48-50`). Touch nothing else in this file (the dead `minmax_norm`/`zscore_standardization` test at `:58` is S-L9, Phase 6).
4. `config_file_templates/config_template_for_pred_classification`: delete line `newdata_centre_scale=FALSE` (`:12`).
5. Grep gate: `newdata_centre_scale` / `NEWDATA_CENTER_SCALE` must return zero hits outside `z_legacy/` and `docs/` after the batch.

**Verify:** `bash -n`; `parse()`; a full P1-style train→predict run still exits 0 with identical behavior (the knob was inert; probabilities must not change — spot-check `data_subset.csv` against a pre-batch run); old config with the knob still set sources without error.

### 4.5 Batch 3b — transform provenance enforcement (M-F10, R-M14, D1/D5)

Both `pred_dat_process.R` and `pred_dat_process_2d.R`, same pattern:

1. **Safe config read (R-M14):** replace the unconditional derefs (`pred_dat_process.R:30-31`, `_2d.R:28-29`) with:

```r
HAS_DAT_CONFIG <- exists("DAT_PROCESS_CONFIG") && !is.null(DAT_PROCESS_CONFIG)
MINMAX_NORM  <- if (HAS_DAT_CONFIG) isTRUE(DAT_PROCESS_CONFIG$MINMAX_NORM)  else NA
ZSCORE_STAND <- if (HAS_DAT_CONFIG) isTRUE(DAT_PROCESS_CONFIG$ZSCORE_STAND) else NA
```

2. **Parse the opt-out** from the new trailing arg: `ALLOW_UNTRANSFORMED <- isTRUE(eval(parse(text = args[N])))` (N = the arg index in each file; `_2d.R` gains arg 7, `pred_dat_process.R` arg 8 — check the call sites updated in the shell below).
3. **Decision table (D1)** replacing the silent `if (exists(...) && !is.null(...))` guard (currently `_2d.R:65-70`, `.R:86-91`):

```r
if (exists("dat_transform_param") && !is.null(dat_transform_param)) {
  # apply as today (unchanged)
} else if ((isTRUE(MINMAX_NORM) || isTRUE(ZSCORE_STAND)) || !HAS_DAT_CONFIG) {
  # provenance conflict (config demanded a transform but the model carries no
  # params) or unverifiable provenance (config absent entirely)
  if (!ALLOW_UNTRANSFORMED) {
    stop("Model '", MODEL_FILE, "' carries no dat_transform_param although the training config requested a transform (or the model's provenance cannot be verified). Predicting untransformed would produce wrong probabilities. Retrain through the training shell, re-merge DAT_PROCESS_CONFIG, or set allow_untransformed_pred=TRUE to proceed anyway.", call. = FALSE)
  }
  warning("allow_untransformed_pred=TRUE: proceeding WITHOUT the training transform for '", MODEL_FILE, "'. Predictions are expected to be wrong if the model was transform-trained.", call. = FALSE)
} else {
  # config present, both flags FALSE: legitimately untransformed model
  message("NOTE: model trained without transform (both flags FALSE); predicting on raw features.")
}
```

The `warning()` must also reach the shell log: both pred shells already redirect R stderr to `PREDICTION_LOG/processing_R_log_*.log` (`2>>`), so no shell logging change is needed; the R-C1 guard turns the `stop()` into a nonzero exit with the message in the log — verify the message is grep-able there.

4. **Shell + config surface (D5):** add `allow_untransformed_pred=FALSE` to `pred_config_init.sh` (completeness check, defaults, echo) and to `config_file_templates/config_template_for_pred_classification`; pass `"$allow_untransformed_pred"` as the new trailing argument in both `pred_dat_process*.R` Rscript calls (`predict_class.sh:34-39`, `connectivity_predict.sh:34-39`).

**Verify:** PC2a/PC2b/PC2c (red before: silent skip / raw R deref crash; green after per the table); P1/P2 predict smoke unchanged (shell-produced models carry both objects → first branch, zero behavior change); a train with `minmax_norm=FALSE` + `zscore_standardization=FALSE` config (cv mode) → predict proceeds via the NOTE branch (this exercises the `dat_transform_param = NULL` persisted case, `cv_ml_svm.R:271`).

### 4.6 Batch 3d — merge/exit-status discipline + contrast sentinel (S-M8, R-L1)

**`src/utils` `merge_rdata` (S-M8):** capture and check the inline Rscript status:

```bash
  Rscript -e '...' "$source_file" "$target_file" "$output_file" 2>>"${OUT_DIR}"/LOG/R_merge_log_$CURRENT_DAY.log
  merge_status=$?
  if [ $merge_status -ne 0 ]; then
    echo -e "${COLOUR_RED}\nERROR: RData merge failed. See ${OUT_DIR}/LOG/R_merge_log_${CURRENT_DAY}.log. Program terminated.${NO_COLOUR}\n" >&2
    exit 1
  fi
  echo -e "Done!\n Merged RData saved: ..."
```

(The existing "Done!" line stays, gated behind the status check.) Callers: `train_class.sh:255`, `connectivity_ml.sh:279` (in scope) and `train_reg.sh:229`, `connectivity_ml_reg.sh:249` (regression — benefits automatically; no regression-file edits). Normal merges are unaffected. Note `merge_rdata` runs inside the training scripts after the model exists, so `exit 1` here leaves the model RData present but unmerged; the error message says so is not needed (the merge log carries the R error).

**`input_dat_process_2d.R` (R-L1/B-N4):** add `quit()` after `cat("contrast_none_existent")` (`:60-61`), matching the conn twin (`input_dat_process.R:76-77`). One line. After this, the sentinel is the last stdout line, so `train_class.sh:53`'s exact-match check fires deterministically.

**Verify:** PC5 (red before: corrupted source → "Done!" + exit 0; green after: red error + exit 1); PC6 (red before: bad contrast → R keeps running, pipeline dies downstream with a makeContrasts-style error and stray artifacts; green after: exit 1 with the contrast banner, no `_2D.csv`/`OUTPUT` artifacts beyond what input processing already wrote — assert on the banner and exit code, not on artifact absence alone, since `setwd` happens before the sentinel); one normal 2D train still merges (`merge_rdata` happy path) and a normal predict still runs.

## 5. Canary designs (Step 0)

Add to `data/leakage_canary/run_predict_smoke.sh` following the existing P-scenario structure (`pass`/`fail` helpers, per-scenario logs under `OUT_ROOT`, no `set -e`). All entries red on the pre-fix tree; red baselines recorded in §10.

| Entry | Findings | Design | Assertion | Expected pre-fix behavior |
|---|---|---|---|---|
| PC1 `permuted_feature_order` | R-M11 (+N-P3-1) | Reuse P1's FS model (`$OUT/p1_repo/OUTPUT/canary_group_final_svm_model.Rdata`) and `p1_subset3.csv`; build `p1_subset3_perm.csv` = same rows, columns permuted except leading `sampleid` (Rscript, fixed permutation). Predict both with `-o` into separate dirs. PC1b: same with `canary_single_feature.csv`-trained P4 model on a 3-row single-feature input | `data_subset.csv` of the permuted run **identical** (columns in model order, values row-for-row) to the original-order run | Permuted run's `data_subset.csv` columns follow the CSV order (assertion fails). PC1b: predict on a single-feature model crashes (`rownames` on a vector / `x[i,]` dims) |
| PC2 `transform_provenance` | M-F10, R-M14 | Three model variants built from P1's model via `Rscript -e load/rm/save`: (a) `dat_transform_param` removed, `DAT_PROCESS_CONFIG` kept; (b) both removed; (c) control = untouched model. Predict `p1_subset3.csv` against each | (a) exit nonzero + log contains the provenance `stop()` message; (a-opt) rerun (a) with config `allow_untransformed_pred=TRUE` → exit 0 + loud warning in `PREDICTION_LOG`; (b) exit nonzero + same message (config absent → unverifiable); (c) exit 0 (unchanged happy path) | (a) exit 0, silent skip, no warning (wrong numbers); (b) raw R load-time deref crash (nonzero but not the clean message — assert the message, so red); opt-out variant does not exist yet |
| PC3 `conn_pred_missing_a` | S-H2 | `connectivity_predict.sh -i canary_conn_transform.mat -s sampleid -b <any .Rdata> -o <dir>` **without `-a`**; no model needs to load (fails in sys_init) | exit nonzero + stderr contains "mandatory" (the `mand_flag_check` message mentioning `-a`) | Passes `-a ""` into R → opaque R failure (read.csv on empty path), no mandatory-flag message |
| PC4 `pred_cli_hygiene` | S-L4, S-M1 | (a) `predict_class.sh ... -p abc`; (b) `-p 0`; (c) wrong `-s` column with P1's model | (a)(b) exit nonzero + "-p requires a positive integer" message, and no R process spawned (assert message only); (c) exit nonzero + the specific "-s or variable not found" banner | (a) proceeds into R with NA cores; (b) proceeds toward `makeCluster(0)`; (c) specific banner absent (generic `check_file` failure instead) |
| PC5 `merge_rdata_status` | S-M8 | Standalone: `( source ./src/utils; OUT_DIR=<tmp with LOG/> CURRENT_DAY=x COLOUR_RED= COLOUR_GREEN_L= NO_COLOUR= start_t=0 merge_rdata <text-file-named-.Rdata> <P1 model copy> )` in a subshell; source RData = a text file with `.Rdata` extension (load fails) | subshell exit nonzero + stdout/stderr contains "merge failed" + **"Done!" absent** | exit 0 + "Done!" printed despite the failed merge |
| PC6 `contrast_sentinel_quit` | R-L1/B-N4 | `train_class.sh -i canary_group.csv -s subjectid -g groupid -c "XX-YY"` (contrast groups not in data), `-o <fresh dir>` | exit nonzero + stdout contains the `contrast_none_existent` banner path (`train_class.sh` contrast error message) | R cats the sentinel then **continues**; shell exact-match check misses it (extra stdout lines); run dies later in univariate/makeContrasts with an unrelated-looking error |

Harness notes:

- PC2 needs a small pred config carrying `allow_untransformed_pred=TRUE`; create it in the scenario from the repo template via `sed` (do not commit a new config file unless the template change from 3b makes one unnecessary — after 3b the template itself carries the variable, so `grep -v`/append is fine).
- PC5 must neutralize color/date vars for a clean grep; keep the real `merge_rdata` code path (do not stub).
- Keep every scenario's `-o` under `$OUT` and pre-create dirs exactly like P-scenarios; append `PC*` to the `ORDER` string and the `case` dispatch.
- Full suite (P0-P5 + PC1-PC6 + the G/T/U/RG/GC entries in `run_canaries.sh`) green at the end of each fix batch, per the cross-cutting plan.

## 6. Acceptance gate (Phase 3)

Roadmap gate, operationalized:

1. **Permuted-column CSV → identical predictions:** PC1 green (byte-identical `data_subset.csv` vs original order; identical feature matrix ⇒ identical probabilities). PC1b green (single-feature predict works).
2. **Missing `dat_transform_param` → chosen loud failure, not silent skip:** PC2a/PC2b/PC2c green (error by default; warned proceed only with `allow_untransformed_pred=TRUE`; healthy models unchanged).
3. **`-a` omitted on conn predict → clean arg error:** PC3 green.
4. **Help text matches actual flags:** `predict_class.sh -h` shows the 2D flow (no `-a`/`.mat`); `connectivity_predict.sh -h` shows the conn flow incl. `-a`; both format lines use `$APP_NAME`; grep gate for knob names clean (§4.4 step 5).
5. All PC entries green; **all pre-existing entries green** (P0-P5, G1/G2, T1/T2, U1, RG1-RG3, GC1-GC7, `verify_transform_fit.R`, the D4 re-gate perm canary from the 2026-12-18 session).
6. Red baselines recorded for every PC entry (proves each bug was real).
7. `bash -n` clean on touched shells; `Rscript -e 'parse(...)'` clean on `pred_classif.R`, `pred_dat_process.R`, `pred_dat_process_2d.R`, `input_dat_process_2d.R`.
8. One full 2D train (regular FS) + predict, one `-l` train + predict, and one conn train + predict (can reuse P1/P2/P3 flows) complete end-to-end on the final tree.

## 7. Out-of-scope reminders (do not touch in Phase 3)

S-L9 (double-source of `src/utils` in `connectivity_predict.sh:10,14`, `LOG/` vs `PREDICTION_LOG/` header, dead `pred_config_init.sh:58` test, "Progream"/"resutls" typos in the pred shells' success banners — Phase 4/4a + 6a; note the typo fixes are tempting while the files are open, but they belong to 6a), S-L1/S-L3 (positional args), S-M3/S-M6/S-M7 (path layer — 4a), S-M5 (config override surface — Phase 5), S-M13-adjacent message work (4c), R-M13/R-M15 (plsda — 4c), the `feature_error`/`none_existent` sentinel-in-sink family in training (6c), repeated sampleids in a prediction batch (Phase 1 addendum, unassigned), the `-p` validation in the four **training** sys_init files (Phase 6), and everything in regression files or `z_legacy/`. If a Phase 3 fix turns out to require touching these, stop and report.

## 8. Post-execution bookkeeping

- **README version history:** draft a dated entry (or fold into the next `A.A.A-YYYYMMDD`), covering: prediction features are matched by model order, not CSV order (R-M11 — *permuted-input predictions change from wrong to right*); single-feature models are predictable (N-P3-1); missing transform provenance now fails loudly with an `allow_untransformed_pred=TRUE` opt-out (M-F10/R-M14 — *new pred config variable*); the inert `newdata_centre_scale` knob is removed (M-F5/R-M10 — *config templates changed*); `merge_rdata` failures abort the training pipeline (S-M8); conn predict validates `-a` (S-H2); sentinel checks precede their assignments and help texts match the scripts (S-M1/S-M2); the 2D contrast sentinel quits (R-L1).
- **Assessment addendum:** append a dated note to `session-20261215-classification_bug_assessment.md` (do not edit §-bodies in place): R-M11 suspicion resolved CONFIRMED via installed-package deparse; new finding N-P3-1; roadmap filing correction for R-L1 (training-side file).
- **Package follow-ups:** none new. (R-M11's root fix is repo-side; a package-side name-matching feature in `rbioClass_svm_predict` would be a nice-to-have — optional request, not required.)
- **Session addendum:** append execution records (per-batch verification output, red baselines, deviations) to this file, per the Phase 2 document's §10 pattern.
- **Not tracked in README:** this session file (session-notes convention).

## 9. Implementation prompt (handoff)

> **Task:** Execute Phase 3 of the classification bug-fix roadmap in `/Users/jingzhang/Documents/git_repo/git_nmt_commandline`. Follow `docs/sessions/session-20261218-phase3_prediction_path_correctness_fix_plan.md` exactly; that document (plus Phase 3 of `docs/sessions/session-20261215-classification_bug_fix_roadmap.md` and the findings S-H2, S-M1, S-M2, S-L2, S-L4, S-M8, M-F10, R-M14, R-M11, M-F5/R-M10, R-L1/B-N4 in `docs/sessions/session-20261215-classification_bug_assessment.md`) is your complete spec. Read all three before editing. Decisions D1-D7 in §2 of the plan are already made and maintainer-signed; implement them as written and do not re-litigate them.
>
> **Hard constraints:**
> - **Step "pre" first:** commit the pending uncommitted D4 re-gate working tree exactly per D3's staging list. `docs/dev_prompts.md` is the user's pre-existing edit — do NOT stage it. After that commit the tree must be clean before any Phase 3 edit.
> - Scope is Phase 3 only (batches 3a, 3c, 3e, 3b, 3d + the PC canary harness). Do not fix anything listed in §7 (out-of-scope reminders). If you find a new blocker, stop and report it; do not expand scope.
> - Line anchors were verified at `ab5cf2c` + the D4 re-gate diff; if the tree has moved, re-locate by content, never edit blind.
> - In shell scripts remember the repo convention: `0` is true, `1` is false for all FLAG variables. `AFLAG=1` means `-a` is missing.
> - Minimal diffs. Do not refactor, re-quote, or re-format untouched lines. Reuse existing helpers (`mand_flag_check`, `pass`/`fail` in the smoke harness, the existing R-C1 guards).
> - Canary-first: build the Step 0 harness and record each PC entry's RED failure on the pre-fix tree BEFORE the corresponding fix commit. Never weaken an assertion to get a pass. After every fix commit, the full suite (P0-P5 + PC + `run_canaries.sh` entries) must be green.
> - One commit per step in the §3 order (pre, 0, 3a, 3c, 3e, 3b, 3d), messages naming the finding IDs. Do not push.
> - Verification after every batch per §4/§6: targeted canary assertions, `bash -n` on touched shells, `parse()` on touched R files, and the full suite before declaring the phase done.
>
> **Batch contents (full details in §4 of the plan doc):**
> - **Step 0 (canaries):** PC1-PC6 per §5 appended to `run_predict_smoke.sh` (driver order + dispatch); red baselines recorded. PC1/PC2/PC4 reuse P1/P2 artifacts; PC3/PC5/PC6 standalone.
> - **3a (S-M1, S-M2, S-H2, S-L2, S-L4):** hoist the `nsamples_to_pred` / `mat_dim` / `nsamples_to_pred` assignments above their sentinel checks in `predict_class.sh` (~:50-57) and `connectivity_predict.sh` (~:50-60); rewrite `src/help_var_pred_class_2d` (2D flow, `$APP_NAME`, no `-a`) and `src/help_var_pred_class_conn` (conn flow, `$APP_NAME`, `-a`); initialize `AFLAG=1` + add `"AFLAG:-a"` to `mand_flag_check` in `sys_init_pred_class_conn.sh`; fix the four `-l`→`-b` / "SMV"→"SVM" message typos; add the `^[1-9][0-9]*$` guard to the `p)` branch in both pred sys_init files.
> - **3c (R-M11, N-P3-1):** `pred_classif.R:72` → `x <- raw_sample_dfm[, svm_rf_selected_features, drop = FALSE]`; first verify (D7) that all four writers persist the feature list in model-matrix order.
> - **3e (M-F5/R-M10):** remove `newdata_centre_scale` from `pred_config_init.sh` (:19,:32,:49), both pred shells' `pred_classif.R` arg lists, `pred_classif.R` (parse at :29 + renumber args[4..9]), and the pred config template; add the "re-centering always applied by package default" comment; grep gate zero hits outside `z_legacy/`+`docs/`.
> - **3b (M-F10, R-M14):** safe `DAT_PROCESS_CONFIG` read + the D1 four-row decision table in both `pred_dat_process*.R`; new `allow_untransformed_pred` config variable (default FALSE) plumbed through `pred_config_init.sh`, the template, and as a trailing arg in both pred shells' `pred_dat_process*.R` calls.
> - **3d (S-M8, R-L1):** `merge_rdata` in `src/utils` captures the Rscript status and aborts (red error + `exit 1`) instead of printing "Done!"; add `quit()` after `cat("contrast_none_existent")` in `input_dat_process_2d.R:60-61`.
>
> **Deliverables:** the seven commits (pre + 0 + five batches); the extended smoke suite with recorded red baselines; a session addendum appended to the plan file (§10) recording per-batch verification output, any deviation with justification, and the drafted README version-history bullet + assessment addendum per §8. Report anything you could not execute as specified instead of improvising.

## 10. Execution addendum (filled during execution, 2026-12-18/19)

Environment: macOS, RBioFS 0.8.4.20261218, e1071mc 1.7.20.20261218, repo `nightly`.
Plan re-verification before execution: every line anchor in §1/§4 re-confirmed against
`ab5cf2c` + the D4 re-gate diff; D7 confirmed by reading the four writers' save-list
construction (`ml_svm.R:311` fits `training[, c("y", svm_rf_selected_features)]` so the
list order == `inputX` order; same for `cv_ml_svm.R:284`; the nofs writers build the list
from `ml_dfm` column order and fit that same order). Arg-index arithmetic confirmed:
`--save` occupies args[6] (2D) / args[7] (conn), so the new opt-out arg lands at args[7]
(`pred_dat_process_2d.R`) / args[8] (`pred_dat_process.R`), matching §4.5.

### 10.1 Commits (execution order)

| Step | Commit | Content |
|---|---|---|
| pre | `292477b` | D4 re-gate tree per D3 (4 ML scripts, README, Phase 2 summary, D4 session doc; `docs/dev_prompts.md` left unstaged) |
| (docs) | `9e2a5ea` | this plan document (added deviation DV1: committed separately so the tree is clean for Step 0) |
| 0 + 3a | `69aae3c` | PC1-PC6 harness + batch 3a (S-M1, S-M2, S-H2, S-L2, S-L4) |
| 3a fix | `cfaee4d` | PC4 harness: isolate `-o` dirs per sub-run (deviation DV2) |
| 3c | `612e59e` | reindex by model feature order + subset `drop=FALSE` (R-M11, N-P3-1) |
| 3e | `c724a30` | remove inert `newdata_centre_scale` knob (M-F5/R-M10) |
| 3b | `50d3d58` | transform provenance decision table + `allow_untransformed_pred` (M-F10, R-M14) |
| 3d | `93c41e9` | `merge_rdata` exit status; contrast sentinel `quit()` (S-M8, R-L1) |
| 3b fix | `825a318` | read `DAT_PROCESS_CONFIG` after `load()` (deviation DV4) |
| 3c completion | `761cace` | `x[i, , drop = FALSE]` at all four loop slice sites (deviation DV3) |

The three `*`-free fixup commits (`cfaee4d`, `825a318`, `761cace`) were discovered during
execution; see the deviations below. Note `cfaee4d`/`825a318`/`761cace` landed after `3d`
chronologically but belong to batches 3a/3b/3c respectively.

### 10.2 Red baselines (Step 0, pre-fix tree)

Red chain executed from a git worktree pinned at `9e2a5ea` (pre-fix HEAD) so the main
tree stayed editable; P1 had already passed on the pre-fix tree in the first (killed)
run. Verdicts, all matching the §5 predictions:

| Entry | Verdict | Red evidence |
|---|---|---|
| PC1 | FAIL (as predicted) | permuted-run `data_subset.csv` differs from original-order run (feature order leaked from CSV); PC1b single-feature predict rc=1 (vector-slice crash) |
| PC2 | FAIL (as predicted) | PC2a exit 0 (silent skip, wrong numbers); PC2a-opt no opt-out warning; PC2b no provenance message (raw deref behavior) |
| PC3 | FAIL (as predicted) | no mandatory-flag message (opaque downstream failure instead) |
| PC4 | FAIL (as predicted, after DV2) | 4a/4b: `-p` validation message absent; 4c: specific `-s` banner absent (generic `check_file` failure instead) |
| PC5 | FAIL (as predicted) | failed merge exited 0 AND printed "Done!" |
| PC6 | FAIL (**worse than predicted**) | bad contrast exited **0** — the pre-fix pipeline did not merely die downstream, it completed a full train as a false success |

Red evidence logs archived under `/tmp/pc3_red_evidence/` (session temp; not committed).

### 10.3 Per-batch verification

- **3a:** `bash -n` clean on both pred shells + both sys_init files; `predict_class.sh -h`
  prints the 2D flow (no `-a`/`.mat`, `$APP_NAME` format line), `connectivity_predict.sh -h`
  prints the conn flow incl. `-a`. Green: PC3, PC4 pass on the fixed tree.
- **3c:** `parse()` clean. Green: PC1 main assertion (permuted run byte-identical to
  original run). Side observation recorded: post-fix `data_subset.csv` column ORDER now
  follows the model's feature list instead of the CSV order (values identical when aligned
  by name; verified with `all.equal` on the P1 model). This is the intended R-M11 change:
  the pre-fix order was only accidentally right when CSV order == model order.
- **3e:** grep gate clean (zero hits outside `z_legacy/`+`docs/`; the two comment-only
  mentions were reworded to keep the gate literal); `bash -n` + `parse()` clean; old-style
  pred config still setting `newdata_centre_scale=TRUE` sources and runs (exit 0,
  "Config file detected and loaded"); the knob's inertness was established by code read
  (parsed, never referenced) — the only `data_subset.csv` differences against pre-fix runs
  are the 3c column-order change above, not the knob.
- **3b:** `bash -n` + `parse()` clean on all touched files. Green: PC2a/PC2a-opt/PC2b/PC2c
  all pass. NOTE-branch check (§4.5, manual): `-x -l` train with `minmax_norm=FALSE` +
  `zscore_standardization=FALSE` (config derived from `config_linear`) persists
  `dat_transform_param = NULL` with `DAT_PROCESS_CONFIG` present and both flags FALSE;
  predict exits 0 and logs "NOTE: model trained without transform (both flags FALSE);
  predicting on raw features." in `PREDICTION_LOG`. This manual test also caught DV4.
- **3d:** `bash -n src/utils` + `parse()` clean. Green: PC5 (corrupt source -> red "merge
  failed" error, exit 1, no "Done!"); PC6 (bad contrast -> exit 1 with the contrast
  banner). Normal merges unaffected: every green train in the suites below ends with the
  "Done!" merge line and a usable model (P1-P4, G/T/U/RG/GC all pass).

### 10.4 Deviations

- **DV1 (plan doc commit):** the plan document itself was committed (`9e2a5ea`) as its own
  docs commit between "pre" and Step 0, which the §3 commit map does not list. Rationale:
  keep the working tree clean for red-baseline runs; no code content.
- **DV2 (PC4 shared `-o`):** the first PC4 implementation gave all three sub-runs one `-o`
  dir; PC4a's successful `pred_dat_process` output then satisfied PC4c's `check_file`,
  turning PC4c's red into a false success (exit 0) and able to mask the green assertion.
  Fixed by isolating `-o` per sub-run (commit after `69aae3c`); PC4's red was re-verified
  with isolated dirs (4c red = generic `check_file` failure, banner absent — exactly the
  §5 prediction). Harness-only change; no product-code impact.
- **DV3 (N-P3-1 was two drops, not one):** §1.3 predicted the subset-level `drop=FALSE`
  would fix single-feature prediction "as a side effect". Execution showed a second drop:
  `x[i, ]` on a single-column data.frame also drops to a plain vector
  (`[.data.frame` default), and `rbioClass_svm_predict` rejects non-matrix/data.frame
  newdata ("newdata has to be either a matrix or data.frame object."). Caught by PC1b on
  the green run (PC1 main assertion was already green). Fixed by `drop = FALSE` at all
  four loop slice sites in both foreach branches; PC1b re-verified green, multi-feature
  path unchanged (`drop=FALSE` is a no-op for multi-column slices).
- **DV4 (3b load-order bug, caught pre-suite by the manual NOTE test):** the first 3b
  implementation placed the safe `HAS_DAT_CONFIG` read BEFORE `load(MODEL_FILE)`, so
  `exists()` never saw the loaded objects and EVERY model fell into the provenance error
  branch. The §4.5 manual NOTE-branch check failed immediately; fixed by moving the read
  after `load()` in both files. The first green-chain launch was killed when this was
  noticed (its PC results were contaminated); the relaunched chain is the recorded one.

### 10.5 Green verification (final tree)

- Smoke suite (`run_predict_smoke.sh`, OUT `/tmp/pc3_green`): P1, P2, P3, P4, P5, P0,
  PC2, PC3, PC4, PC5, PC6 PASS. PC1 recorded FAIL only for PC1b, which predates the DV3
  fixup commit; PC1b was re-verified green directly after the fix, and the full suite was
  relaunched on the final tree (results appended in §10.6).
- Canary suite (`run_canaries.sh`, OUT `/tmp/pc3_green_canaries`): rc=0, zero FAIL lines.
  G1, G2, T1, T2 (incl. both `verify_transform_fit.R` checks), U1, RG1, RG2, RG3,
  GC1-GC7 all PASS (GC6/GC7 exit=1 are the intentional sentinel exits their PASS
  verdicts expect).
- Not re-run (outside the gate's suite list per §5): `run_canaries_conn.sh`,
  `run_canaries_conn_reg.sh`. The shared code they exercise (`merge_rdata` happy path,
  training input processing) is covered by RG1-RG3 (regression trains) and P3 (conn
  train+predict). The D4 re-gate perm canary from the 2026-12-18 session is a manual,
  one-off run; Phase 3 touched no perm-warning code path (the four ML scripts are
  unchanged since that session's commit).

### 10.6 Final-tree smoke re-run (post-DV3) — GATE RESULT

`bash data/leakage_canary/run_predict_smoke.sh /tmp/pc3_green_final all` on the final
tree: **rc=0, passed: 12 failed: 0** — P1, P2, P3, P4, P5, P0, PC1 (incl. PC1b), PC2,
PC3, PC4, PC5, PC6 all PASS. Combined with the canary suite (rc=0, zero FAILs, §10.5)
and the manual checks (§10.3), acceptance gate items 1-8 are satisfied: permuted-column
identity (PC1), loud provenance failure + opt-out (PC2), conn `-a` validation (PC3),
help/CLI hygiene (PC4 + manual `-h` checks + grep gate), all entries green (item 5, with
the §10.5 scope notes), red baselines recorded (item 6, §10.2), `bash -n`/`parse()` clean
(item 7), and full train+predict E2E in all three modes (item 8: P1 regular FS, P2 `-l`,
P3 conn).

### 10.7 Post-suite review hardening and bookkeeping notes

An independent code review of `ab5cf2c..HEAD` (delegated, read-only) found no blockers
or majors and signed off D1-D7 as implemented. Three items were applied in a hardening
commit after the gate run: **M1** (explicit TRUE/FALSE opt-out parse with a descriptive
error instead of the opaque `eval(parse())` crash — re-verified: NOTE branch exit 0,
malformed `allow_untransformed_pred=yes` → exit 1 with the descriptive message),
**M2** (PC2a-opt grep tightened to the R warning fragment in `PREDICTION_LOG` only;
PC2 re-run green), **N1** (`local merge_status`). Recorded but NOT changed:
**M3** (a present-but-flagless `DAT_PROCESS_CONFIG` lands in the NOTE branch; the D1
table is silent on this middle case — left as specified; candidate unassigned defect),
**M4** (an old pred-config missing `allow_untransformed_pred` falls back to ALL defaults
via the pre-existing all-or-nothing completeness check — user-facing caveat recorded in
the session summary), **N2** (pre-existing wrong sed comment on a moved line — 6a typo
territory), **N3** (bookkeeping: Step 0 and 3a were committed together as `69aae3c`;
the §4.4 grep gate is read as excluding the §8-mandated README version-history bullet,
which necessarily names the removed knob). **N4** (PC6 uses `-l` for speed; the sentinel
path and assertions are unaffected).
