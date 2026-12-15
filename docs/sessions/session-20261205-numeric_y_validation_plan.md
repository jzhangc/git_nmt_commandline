# Early numeric-y validation for the regression pipelines: assessment and implementation plan

Date: 2026-12-05
Scope: `R_files/reg_input_dat_process_2d.R`, `R_files/reg_input_dat_process.R`,
`train_reg.sh`, `connectivity_ml_reg.sh`.
Origin: the "Recommendation (not done, out of scope)" residual in
`docs/sessions/session-20261130-k_option_deprecation.md` (found during verification
Round 3, run R7). This document assesses that recommendation and produces the
implementation plan plus a detailed prompt. No code is changed here.

## Assessment of the recommendation

**Verdict: valid, still needed, and correctly scoped. Worth implementing.**

Evidence gathered during this assessment:

1. **The failure mode is real and reproducible.** Session doc Round 3 (R7) ran
   `train_reg.sh` on `data/2_tabular/working_el_rev2_effort.csv` with
   `-y effort`, where `effort` is categorical (none/low/medium/high). The
   pipeline ran the univariate stage and then burned the full nested CV before
   dying deep inside RBioFS (`splines::ns()` on a non-numeric response) with an
   error that gives the user no hint that the cause is the response column.
   The csv is still in the repo at that path, so the reproduction case exists.

2. **No existing gate catches it.** Both processors validate exactly three
   things about y before writing `_2D.csv`:
   - `reg_input_dat_process_2d.R:37-48`: `none_existent` (column missing),
     `na_values` (any incomplete row), `single_value` (one unique y value).
   - `reg_input_dat_process.R:49-64`: `none_existent`, `unequal_length`,
     `na_values` (NA among unique y values), `single_value`.
   A multi-valued character/logical y passes all of them (`length(unique(...))`
   works on character) and flows into the ML stage.

3. **The fix pattern already exists and is cheap.** The processors emit a
   snake_case token on stdout and `quit()`; the entry scripts read the first
   stdout line into `group_summary` and match it in an if/elif chain
   (`train_reg.sh:41-51`, `connectivity_ml_reg.sh:41-54`), printing a red
   error to stderr and exiting 1. Adding one token plus one `elif` per script
   is a minimal, consistent change.

4. **Placement is correct: at the input processor, not in the ML scripts.**
   All four regression ML scripts (`reg_ml_svm*.R`, `cv_reg_ml_svm*.R`) read
   the `_2D.csv` the processor writes, so gating at the processor covers every
   `-x`/`-l` combination in one place. It also runs before the univariate
   stage, so the failure costs seconds instead of the full CV.

5. **Scope check.** Prediction scripts are unaffected (they consume a model
   RData, not a user-supplied y). Classification pipelines are unaffected
   (categorical y is legitimate there). The change touches only the two
   regression entry paths, matching the recommendation's scope.

Design decisions to lock in before implementing:

- **Token name:** `non_numeric_y` (consistent with `single_value` /
  `na_values` / `none_existent` / `unequal_length`).
- **Predicate:** `!is.numeric(y_col)`. This rejects character (the reported
  case) and logical (read from TRUE/FALSE csv cells) columns. Both would fail
  downstream in `splines::ns()`/e1071 anyway, so rejecting early with a clear
  message is strictly better. Numeric-integer ordinal encodings (the R7b
  workaround) pass, which is the desired behavior: the tool cannot and should
  not judge whether an ordinal encoding is meaningful.
- **Check order:** insert the new check *after* the existing `single_value`
  check in both R scripts, so more specific diagnostics keep priority
  (a one-value categorical y reports `single_value`, a NA-containing y
  reports `na_values`). The checks are independent `if ... cat(...) ... quit()`
  blocks; the new one follows the same shape.
- **The shell must read the token as the FIRST stdout line**, which the
  existing `sed -n "1p"` pattern already guarantees (the token block quits
  before any other `cat`).

## Implementation plan

### Step 1: `R_files/reg_input_dat_process_2d.R`

Insert after the `single_value` block (currently lines 45-48), before the `y`
extraction at line 50:

```r
if (!is.numeric(raw_csv[, DAT_PROCESS_CONFIG$Y_VAR])) {
  cat("non_numeric_y")
  quit()
}
```

### Step 2: `R_files/reg_input_dat_process.R`

Insert after the `single_value` block (currently lines 61-64), before the `y`
extraction at line 66:

```r
if (!is.numeric(annot[, DAT_PROCESS_CONFIG$Y_VAR])) {
  cat("non_numeric_y")
  quit()
}
```

Note the different container name (`annot`, the annotation csv) and that this
script reads y from the annotation file, not the mat.

### Step 3: `train_reg.sh`

Add an `elif` to the token chain at lines 42-51, after the `single_value`
branch:

```bash
elif [ "$group_summary" == "non_numeric_y" ]; then
	echo -e "${COLOUR_RED}\nERROR: the outcome variable (-y) is not numeric. Regression requires a numeric response (continuous or ordinally encoded). Encode categorical responses numerically, or use the classification pipeline instead. Program terminated.${NO_COLOUR}\n" >&2
	exit 1
```

(Maintain the existing style: tabs for indentation, `${COLOUR_RED}`/`${NO_COLOUR}`,
stderr redirect, `exit 1`.)

### Step 4: `connectivity_ml_reg.sh`

Same `elif` after the `single_value` branch (currently line 51-53), wording
adjusted to the annotation file:

```bash
elif [ "$group_summary" == "non_numeric_y" ]; then
	echo -e "${COLOUR_RED}\nERROR: the outcome variable (-y) in the annotation file is not numeric. Regression requires a numeric response (continuous or ordinally encoded). Encode categorical responses numerically, or use the classification pipeline instead. Program terminated.${NO_COLOUR}\n" >&2
	exit 1
```

### Step 5: `README.md` changelog

Add an entry (next `0.5.x-<date>` slot) noting: early numeric-y validation in
both regression input processors; categorical/logical responses now fail in
seconds with a clear message instead of failing mid-nested-CV.

### Step 6: `AGENTS.md`

No change expected (the flag conventions and data-transform sections are
unaffected). If the "Common pitfalls" section grows a validation list during
implementation, add the new token there; otherwise skip.

## Verification plan

No formal test suite exists in this repo; verification is runtime smoke tests
per repo convention. Scratch dir:
`/private/var/folders/h0/y9lck4c90jzgw8k3xs0h6zlc0000gn/T/opencode/nycheck/`.

| # | Check | Command / data | Expected |
|---|---|---|---|
| V1 | Negative, 2D path | `bash train_reg.sh -i data/2_tabular/working_el_rev2_effort.csv -s subjectid -y effort -o $T/v1` | Exit 1 within seconds (no ML-stage log lines), red `non_numeric_y`-style error on stderr, first line of `LOG/processing_shell_log_*.log` is `non_numeric_y`, no `_2D.csv`/model files written to `OUTPUT/` |
| V2 | Negative, logical y | Scratch csv with a TRUE/FALSE y column, same command shape | Same as V1 (proves the predicate covers logical, not just character) |
| V3 | Positive, 2D path (no false rejection) | `bash train_reg.sh` with a numeric y (e.g. the ordinally encoded effort scratch csv from the 2026-11-30 session R7b, or a numeric column of `data/2_tabular/freq_4_beta_power.csv`) | Pipeline proceeds past the gate; `non_numeric_y` never appears; run behaves as before the change (full green run per R7c or the documented data-dependent failure) |
| V4 | Negative, conn path | Scratch annot csv with a categorical y column + any small `.mat` (or modify a canary annot in scratch), `bash connectivity_ml_reg.sh` | Same as V1 with the annotation-file wording; verify the `elif` in `connectivity_ml_reg.sh`, not just `train_reg.sh` |
| V5 | Positive, conn path | Canary annot with numeric y (`data/leakage_canary/canary_data/annot_conn.csv` if its y is numeric, else a scratch numeric annot) | Pipeline proceeds past the gate |
| V6 | Existing gates unchanged | V1 variant with `-y nonexistent_col` | Still `none_existent` message (check order preserved) |

Also verify: `bash -n train_reg.sh && bash -n connectivity_ml_reg.sh` (syntax)
and a quick `Rscript -e 'parse("R_files/reg_input_dat_process_2d.R"); parse("R_files/reg_input_dat_process.R")'` (no syntax errors).

Risk surface is small: the only behavior change is that a previously
late-failing run now fails early. Any numeric y (including integers and the
ordinal-encoding workaround) passes `is.numeric`, so no working configuration
is rejected.

## Detailed implementation prompt

Copy everything below the line into a fresh session to implement the fix.

---

**Prompt: implement early numeric-y validation for the regression pipelines**

Repo: `/Users/jingzhang/Documents/git_repo/git_nmt_commandline`. Read
`AGENTS.md` first. Context: `docs/sessions/session-20261130-k_option_deprecation.md`
(Residuals section, "Recommendation", and Verification Round 3/R7) and
`docs/sessions/session-20261205-numeric_y_validation_plan.md` (the assessment and plan
you are implementing; follow that plan exactly).

Task: regression requires a numeric response, but today a categorical y (e.g.
`effort` = none/low/medium/high in `data/2_tabular/working_el_rev2_effort.csv`)
passes every input-validation gate, runs the univariate stage and a full
nested CV, and then fails deep inside RBioFS (`splines::ns()`) with a confusing
error. Add an early gate: a new `non_numeric_y` token emitted by both
regression input processors, matched by a new `elif` in both regression entry
scripts, so a non-numeric response fails in seconds with a clear message.

Changes (keep each one minimal; do not refactor anything else):

1. `R_files/reg_input_dat_process_2d.R`: after the existing `single_value`
   check block (the one that does `cat("single_value"); quit()`), and before
   the `y <- raw_csv[, DAT_PROCESS_CONFIG$Y_VAR]` line, add:

   ```r
   if (!is.numeric(raw_csv[, DAT_PROCESS_CONFIG$Y_VAR])) {
     cat("non_numeric_y")
     quit()
   }
   ```

2. `R_files/reg_input_dat_process.R`: after its `single_value` block and
   before the `y <- annot[, DAT_PROCESS_CONFIG$Y_VAR]` line, add the same
   check against `annot` (this script's response comes from the annotation
   csv):

   ```r
   if (!is.numeric(annot[, DAT_PROCESS_CONFIG$Y_VAR])) {
     cat("non_numeric_y")
     quit()
   }
   ```

3. `train_reg.sh`: in the `group_summary` if/elif chain (the block that
   handles `none_existent` / `na_values` / `single_value`), add after the
   `single_value` branch:

   ```bash
   elif [ "$group_summary" == "non_numeric_y" ]; then
   	echo -e "${COLOUR_RED}\nERROR: the outcome variable (-y) is not numeric. Regression requires a numeric response (continuous or ordinally encoded). Encode categorical responses numerically, or use the classification pipeline instead. Program terminated.${NO_COLOUR}\n" >&2
   	exit 1
   ```

   Preserve the file's existing style: tabs, colour variables, stderr
   redirect, `exit 1`.

4. `connectivity_ml_reg.sh`: same `elif` after its `single_value` branch,
   wording: `ERROR: the outcome variable (-y) in the annotation file is not
   numeric. ...` (rest identical to item 3).

5. `README.md`: add a changelog entry in the existing `0.5.x-<date>` style:
   early numeric-y validation in the regression input processors;
   categorical/logical responses now fail immediately with a clear message.

Do NOT change: the classification scripts or processors, the prediction
scripts, the ML/CV R scripts, or the ordering of the existing validation
checks (the new check goes after `single_value` so existing diagnostics keep
priority). The predicate is `!is.numeric(y)`; do not attempt to detect or
auto-encode ordinal values.

Verification (run all; report results in a table like the 2026-11-30 session
doc):

- Syntax: `bash -n train_reg.sh && bash -n connectivity_ml_reg.sh` and
  `Rscript -e 'parse("R_files/reg_input_dat_process_2d.R"); parse("R_files/reg_input_dat_process.R")'`.
- V1 (negative, 2D): `mkdir -p $T/v1 && bash train_reg.sh -i data/2_tabular/working_el_rev2_effort.csv -s subjectid -y effort -o $T/v1`
  where `$T=/private/var/folders/h0/y9lck4c90jzgw8k3xs0h6zlc0000gn/T/opencode/nycheck`.
  Expect: exit 1 in seconds, the red error on stderr, `non_numeric_y` as the
  first line of `$T/v1/LOG/processing_shell_log_*.log`, and no `_2D.csv` or
  model files under `$T/v1/OUTPUT/`.
- V2 (negative, logical y): make a scratch csv copy of a small tabular file
  with the y column replaced by TRUE/FALSE values; expect the same behavior.
- V3 (positive, no false rejection): run `train_reg.sh` with a numeric y
  (ordinal-encoded effort scratch csv if available, or any numeric column);
  expect the pipeline to proceed past the gate normally (a full green run or
  a known data-dependent downstream failure, never `non_numeric_y`).
- V4/V5 (conn path): exercise `connectivity_ml_reg.sh` with a categorical-y
  annot (V4, fails fast) and a numeric-y annot (V5, proceeds). You may build
  small scratch annot csvs; if a full conn run is impractical, at minimum run
  `R_files/reg_input_dat_process.R` directly with scratch args to prove the
  token fires, and state that the shell-level V4/V5 were not run.
- V6 (order preserved): `-y nonexistent_col` still produces the
  `none_existent` error.

Constraints: this repo has no formal test suite; do not add one. Do not
commit. Follow the repo conventions in `AGENTS.md` (shell 0/1 flag inversion
is irrelevant here but do not "fix" it; scripts run from the repo root).
Finish by reporting: the diff summary, the verification table, and any
deviation from the plan with its reason.

---

## Out of scope (unchanged residuals from the source doc)

This plan does not address: the regression nested-CV group-awareness residual
(`rbioClass_svm_ncv_fs` row-level outer folds, `group_aware_svm_cv()`
application), the D1 pcutoff edge (already fixed per
`docs/sessions/session-20261202-d1_root_cause_and_fix_plan.md`), the CV-only PLS-DA
validation leak, or the missing regression canary. A regression canary dataset
with a categorical-y negative case would be a natural follow-up once a canary
suite for regression exists.