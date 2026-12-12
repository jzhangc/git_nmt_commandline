# `-k` deprecation residuals: regression canary coverage and stale wording — assessment

Date: 2026-12-10
Scope: the two residuals listed in `docs/sessions/session-20261130-k_option_deprecation.md`
(lines 184-187) that were still open at the time of this assessment:

1. **Canary coverage:** `data/leakage_canary/` covers the two classification
   pipelines only; no regression canary exists.
2. **Stale wording:** `data/test_util.sh` (scratch) and the generated
   `data/docs/*.html` still carry pre-change `-k`/`_w_prior.csv` wording.

Task: assess the current state of both residuals, propose solutions, and
record a detailed implementation prompt for the fix. No code was changed in
this session.

---

## Issue 1 assessment — canary coverage

### Status: partially resolved by the 2026-12-06 session; one real gap remains

The residual as written ("no regression canary exists") is **stale**. The
regression group-awareness work (2026-12-06,
`docs/sessions/session-20261206-reg_nested_cv_group_awareness_implementation.md`)
added a regression canary to the 2D suite:

| Asset | Evidence |
|---|---|
| `canary_reg_group.csv` (Canary 4 in `make_canaries.R:100-126`: 40 subjects x 4 rows, continuous subject-level outcome = subject RE sd 1 + within-subject noise sd 0.25, 16-bit fingerprint + F_sig + F_noise + 48 noise = 66 features) | file present in `data/leakage_canary/canary_data/`; honest group-aware RMSE ~1.03 vs row-level-leak ~0.25 |
| RG1 (`-l -x`), RG2 (`-u -x`), RG3 (regular) entries in `run_canaries.sh:70-75`, RMSE summary block at `run_canaries.sh:91-96` | all three verified PASS in the 2026-12-06 implementation doc (final CV RMSE 1.1603 / 1.1110 / 1.2044, honest level; `Group-aware CV folds: ON (sampleid-level)`) |

### What is genuinely still open

- **Gap A (the real coverage hole): regression *connectivity* has no canary.**
  `run_canaries_conn.sh` drives `connectivity_ml.sh` (classification conn)
  only; nothing exercises `connectivity_ml_reg.sh` end to end. The current
  matrix:

  | Pipeline | 2D | conn |
  |---|---|---|
  | Classification | `run_canaries.sh` G1/G2/T1/T2/U1 | `run_canaries_conn.sh` G1/T1/T2/U1/U2 |
  | Regression | `run_canaries.sh` RG1-RG3 | **(none)** |

  The regression group-aware fix (2026-12-06) lives in the shared R files
  (`reg_ml_svm.R`, `cv_reg_ml_svm.R`, `dat_transform.R`), so the 2D RG
  entries cover the shared logic indirectly, but the conn regression entry
  script, its flag plumbing, and `reg_input_dat_process.R` (the .mat path,
  which has its own non-numeric-column handling history) are unexercised by
  any canary.
- **Gap B (documentation hygiene):** the residual lists themselves are stale.
  `docs/sessions/session-20261130-k_option_deprecation.md:184-187` and
  `docs/dev_prompts.md:80` still state "no regression canary exists" and
  "stale wording" as open. Both should be annotated with pointers to the
  resolution status (RG entries added 2026-12-06; this document).
- **Observation C (adjacent, needs a user decision — not fixed here):**
  `data/` is gitignored (`.gitignore:2`), verified with
  `git check-ignore -v`: the *entire* canary suite (including
  `run_canaries.sh`, `make_canaries*.R`, `verify_transform_fit.R`),
  `data/test_util.sh`, and `data/docs/*.html` are untracked local files.
  The leakage canaries are the repo's only regression-protection assets and
  are referenced by `AGENTS.md`; they would be lost on a fresh clone. A
  targeted negation pattern (e.g. `!data/leakage_canary/`) would version the
  suite while keeping large data files out. Because this changes repo
  persistence behavior, it is left as an explicit decision point, not part of
  the default prompt.

### Proposal for Issue 1

1. Add a regression conn canary (Gap A): extend `make_canaries_conn.R` with a
   `canary_conn_reg_group.mat` (same design language as the 2D Canary 4:
   40 subjects x 4 slices, continuous subject-level outcome in the
   annotation, 16-bit fingerprint + F_sig + noise over the 120 edges) and add
   `RG1R`/`RG2R`/`RG3R` entries to a new `run_canaries_conn_reg.sh` (or as a
   section of `run_canaries_conn.sh`) driving `connectivity_ml_reg.sh`.
   Expected honest final-CV RMSE ~1.03; a row-level (leaking) fold assignment
   collapses RMSE toward the within-slice noise sd (~0.25).
2. Annotate the two stale residual lists (Gap B).
3. Decide on versioning `data/leakage_canary/` (Observation C) separately.

---

## Issue 2 assessment — stale wording inventory

All stale spots were located by grep; line numbers verified 2026-12-10.

### `data/test_util.sh` (scratch copy of an early `train_class.sh`; 607 lines)

| Line | Content | Why stale |
|---|---|---|
| 35 | `-k: if to incorporate univariate prior knowledge to SVM analysis. NOTE: -k and -u are mutually exclusive.` | `-k` is a deprecated alias of `-u`; the mutual-exclusion check was removed 2026-11-30 |
| 71-73 | `UFLAG=1` / `KFLAG=1  # prior univariate knowledge` | `KFLAG` was removed from all live `sys_init_*.sh` on 2026-11-30 |
| 167-171 | `k)` case sets `KFLAG=0`; `u)` sets `UFLAG=0` | live scripts: `k)` prints the deprecation WARNING and sets `UFLAG=0; CVUNI=TRUE` (`scripts/sys_init_class_2d.sh:120-131`) |
| 195-196 | `ERROR: Set either -u or -k, but not both.` | this error must no longer exist; `-k -u` together is legal and equals `-u` |

### `data/docs/index.html` (generated interactive workflow doc; 1330 lines) and `data/docs/NMT_interactional.html` (1355 lines, near-identical copy)

No generator script for these files exists anywhere in the repo (grep for
`NMT_interactional` / `data/docs` finds only session docs), so they can only
be patched surgically, not regenerated. Stale spots (identical content in
both files; line numbers for `index.html` / `NMT_interactional.html`):

| Line(s) | Content | Why stale |
|---|---|---|
| 525, 613 | univariate node subtitle `(-k skip / -u filter)` | `-k` no longer skips anything; it is an alias of `-u` (in-fold screening). Univariate is optional/plots-only since the 2026-11-26 audit |
| 840 (+ detail card 1192-1196 / 1170-1174) | `*_w_prior.csv` described as "Selected features ... features used for downstream ML training" / "Input for ML training scripts" | since the 2026-11-26 audit no pipeline feeds `_w_prior.csv` to the ML step; the ML step consumes the raw `_2D.csv` |
| 990 / 960 | `univariate.R` detail: "`-k` = Prior knowledge mode (skips univariate) ... Without `-k` or `-u` = Apply filter" | pre-change semantics; wrong on both counts (old `-k` actually forced `uni_analysis=TRUE`; `-u` does in-fold screening, not a filter gate on this script) |
| 991 / 961 | Outputs list `*_w_prior.csv (feature subset)` | artifact-only now; not a feature subset fed downstream |
| 1001 / 971 | `univariate_2d.R` detail: "`-k` = Skip univariate filter / `-u` = Enable feature filtering" | same as above |

Note the HTML also mislabels the flag semantics generally (0/1 flag
convention aside), but the rows above are the specific pre-change
`-k`/`_w_prior.csv` wording named in the residual.

### Proposal for Issue 2

- `data/test_util.sh`: it is an untracked scratch file that has already
  drifted from every live entry script. Two options:
  - **Option A (recommended, non-destructive): align it** with post-change
    semantics (deprecation WARNING in the `k)` case, `UFLAG=0; CVUNI=TRUE`,
    mutual-exclusion error removed, help text matching
    `src/help_var_class_2d:19-20`).
  - **Option B: delete it** (destructive; needs explicit user confirmation
    per repo safety rules). Rationale: as scratch it will drift again; the
    canary suite is the maintained artifact.
- `data/docs/*.html`: surgical patch of the 7 spots in each file with the
  exact replacement text below. No regeneration is possible (no generator).

---

## Detailed implementation prompt

The following prompt is self-contained and can be handed to an implementer
(as-is or with Option/Gap choices toggled).

```text
Repo: /Users/jingzhang/Documents/git_repo/git_nmt_commandline (bash + R
neuroimaging ML CLI; see AGENTS.md for flag conventions: in shell flags 0 =
true, 1 = false; -k is a deprecated alias of -u since 2026-11-30).

Do three tasks. Keep every change minimal and scoped; do not refactor.

=== TASK 1: regression connectivity canary (Gap A) ===

1. In data/leakage_canary/make_canaries_conn.R, add a fifth canary dataset
   "canary_conn_reg_group.mat" for the regression conn pipeline, mirroring:
   - the 2D regression canary (Canary 4 in make_canaries.R:100-126: 40
     subjects x 4 rows/slices, continuous subject-level outcome y =
     per-subject random effect sd 1 + within-slice noise sd 0.25, so honest
     group-aware RMSE ~ sqrt(1 + 0.25^2) ~ 1.03 while a row-level leaking
     fold assignment collapses RMSE toward 0.25);
   - the existing conn canary geometry (160 slices, 16x16 symmetric matrices,
     120 upper-triangle edges; edges 1:16 = random binary 16-bit subject
     fingerprint constant within subject; edge 17 = F_sig; edges 18:120 pure
     noise; deterministic seed; sampleid repeats 4x per subject).
   The regression annotation needs a numeric y column: write a parallel
   annotation csv (e.g. annot_conn_reg.csv with columns sampleid, score) or
   extend the existing annotation mechanism the way connectivity_ml_reg.sh
   expects (inspect connectivity_ml_reg.sh usage text and
   scripts/sys_init_reg_conn.sh first to determine how the regression conn
   script receives sampleid and the response variable; do NOT invent flags —
   if the script has no -y equivalent, STOP and report the plumbing gap
   instead of hacking around it).
2. Add regression entries to a new file
   data/leakage_canary/run_canaries_conn_reg.sh, modeled on
   run_canaries_conn.sh (same set -e, REPO/CAN/OUT scaffolding, run()
   helper, per-run stdout logs). Entries (use the conn common args pattern
   from run_canaries_conn.sh:50 with the reg annotation):
   - RG1R: CV-only, -l -x  (nofs; isolates fold-assignment leakage)
   - RG2R: CV-only, -u -x  (in-fold univariate + nested CV)
   - RG3R: regular mode    (train/test split + group_aware_svm_cv)
   Then a summary block greping each *_svm_results.txt for
   "Group-aware CV folds|per-fold CV RMSE|final CV RMSE|nested.cv.rmse"
   (copy the pattern from run_canaries.sh:91-96). Header comment documenting
   expected honest RMSE ~1.03 vs leak ~0.25, same style as the existing
   suite headers.
3. Run the new suite once (bash data/leakage_canary/run_canaries_conn_reg.sh
   <scratch-out-dir>) and record the three RMSE readings in the header
   comment or in the session doc. If a run fails, diagnose with the
   systematic-debugging protocol; do not weaken the canary to make it pass.

=== TASK 2: stale wording in data/test_util.sh (Issue 2) ===

Use Option A (align; the recommended default). [If the user approved
Option B, delete data/test_util.sh instead and skip to TASK 3.]

Apply these edits, matching the live post-change semantics in
scripts/sys_init_class_2d.sh:120-135 and src/help_var_class_2d:19-20:

1. Line ~35 (help text): replace
   "-k: if to incorporate univariate prior knowledge to SVM analysis. NOTE: -k and -u are mutually exclusive. \n"
   with the DEPRECATED wording from src/help_var_class_2d:19, and replace the
   following -u line with the primary-option wording from
   src/help_var_class_2d:20.
2. Lines ~167-171: change the "k)" case body to exactly what the live
   sys_init_class_2d.sh does: print the deprecation WARNING to stderr
   (same text, scripts/sys_init_class_2d.sh:125) and set UFLAG=0 and
   CVUNI=TRUE. Remove any KFLAG assignment; if a "KFLAG=1" default line
   exists (~line 73), delete it.
3. Lines ~195-196: delete the mutual-exclusion check block entirely
   ("if [[ $KFLAG -eq 0 && $UFLAG -eq 0 ]] ... ERROR: Set either -u or -k,
   but not both."). -k -u together must not error.
4. Sanity: bash -n data/test_util.sh must pass. If the file has other
   references to KFLAG, grep for KFLAG and remove/alias them consistently.
   Do NOT touch anything under data/z_archive/ (deprecated copies; the
   "Set either -u or -k" hits there are expected and stay).

=== TASK 3: stale wording in data/docs/*.html (Issue 2) ===

Patch data/docs/index.html and data/docs/NMT_interactional.html with
identical replacements (line numbers differ between the two files; match by
content, not line number). There is no generator, so edit in place. Do not
restructure the HTML/CSS.

1. Both univariate node subtitles (index.html:525, 613):
   replace "(-k skip / -u filter)" with
   "(optional; plots/tables only since 2026-11-26)"
2. index.html:840 output card title stays "*_w_prior.csv" but change its
   description "Selected features" to "Univariate artifact (plots/tables
   only; not fed to ML)".
3. output-4 detail card (index.html:1192-1196; NMT_interactional.html
   ~1170-1174): replace the Purpose text
   "DataFrame containing only features that passed univariate filter + rRF-FS selection. These are the features used for downstream ML training."
   with
   "DataFrame written by univariate*.R as a whole-dataset univariate screen artifact. Since the 2026-11-26 leakage audit it is NOT fed to the ML step; the ML step consumes the raw *_2D.csv with in-fold screening."
   and in the Usage block replace "Input for ML training scripts" with
   "Reference artifact only (plots/tables)".
4. univariate.R Condition section (index.html:990;
   NMT_interactional.html:960): replace the flag bullets
   "• <code>-k</code> = Prior knowledge mode (skips univariate)<br><p>• <code>-u</code> = Enable feature selection</p><p>• Without <code>-k</code> or <code>-u</code> = Apply filter"
   with
   "• <code>-k</code> = DEPRECATED alias of <code>-u</code><br>• <code>-u</code> = in-fold univariate screening inside each nested CV fold (leak-free); this script itself remains optional (plots/tables only)".
5. univariate.R Outputs section (index.html:991;
   NMT_interactional.html:961): replace "*_w_prior.csv (feature subset)"
   with "*_w_prior.csv (artifact; not fed to ML)".
6. univariate_2d.R Condition section (index.html:1001;
   NMT_interactional.html:971): replace
   "• <code>-k</code> = Skip univariate filter<br><p>• <code>-u</code> = Enable feature filtering"
   with
   "• <code>-k</code> = DEPRECATED alias of <code>-u</code><br>• <code>-u</code> = in-fold univariate screening (leak-free)".
7. Verify: grep -n '\-k\b\|w_prior\|mutually' on both files must show only
   the new wording (plus unrelated CSS class names like .code-key); open
   both files in a browser or check that the JS detail-object syntax is
   still valid (balanced quotes/braces in the edited string literals).

=== TASK 4: documentation hygiene (Gap B) ===

1. docs/sessions/session-20261130-k_option_deprecation.md: append a short "Residual
   status update (2026-12-10)" note at the end of the Residuals section (or
   annotate the two bullets inline) stating: the regression canary residual
   was resolved for 2D on 2026-12-06 (RG1-RG3, see
   docs/sessions/session-20261206-reg_nested_cv_group_awareness_implementation.md)
   and for conn on <date of TASK 1>, and the stale-wording residual was
   resolved per docs/sessions/session-20261210-k_deprecation_residuals_assessment.md.
   Do not rewrite history in the document; annotate only.
2. docs/dev_prompts.md line ~80: mark the corresponding bullet as done with
   the same pointers.

=== CONSTRAINTS ===

- Never touch data/z_archive/ or z_legacy/.
- data/ is gitignored; these are local files — no git operations needed, and
  do NOT modify .gitignore unless explicitly asked.
- Do not change any live entry script, R file, or config template.
- Follow the repo's flag convention (0 = true, 1 = false) when editing shell.

=== VERIFICATION ===

1. bash -n on every edited .sh file.
2. New conn-reg suite: all three entries exit 0 and their RMSE summaries sit
   at the honest level (~1.0-1.3); report the actual numbers.
3. grep proofs: no "mutually exclusive" / "Set either -u or -k" outside
   z_archive/z_legacy; no "skips univariate" / "used for downstream ML
   training" in data/docs/*.html.
4. Run the existing 2D canary RG entries once (run_canaries.sh RG1-RG3 or at
   least RG1) to confirm nothing in the shared paths regressed.
```

---

## Verification plan for this session's proposal

No code changed; nothing to verify beyond the evidence cited above:

- RG1-RG3 presence and PASS: `run_canaries.sh:70-75, 91-96` and
  `docs/sessions/session-20261206-reg_nested_cv_group_awareness_implementation.md`
  (V2/V3/V4 PASS rows).
- Conn-reg absence: `run_canaries_conn.sh` invokes only `connectivity_ml.sh`
  (line 46); no other script in `data/leakage_canary/` references
  `connectivity_ml_reg.sh`.
- Stale-wording inventory: greps reproduced in the tables above.
- Gitignore observation: `git check-ignore -v data/test_util.sh
  data/docs/index.html data/leakage_canary/run_canaries.sh` all resolve to
  `.gitignore:2:data`.

## Out of scope / decisions deferred to the user

1. Whether to version `data/leakage_canary/` via a `.gitignore` negation
   pattern (Observation C). Changes repo persistence; needs explicit approval.
2. Whether to delete `data/test_util.sh` instead of aligning it (Option B).
3. Whether the canary suites should gain automated pass/fail thresholds
   (currently they print summaries for manual reading; changing that is a
   suite-wide redesign, consistent-across-suites work, not a residual fix).
4. The `docs/dev_prompts.md` backlog entry is annotated, not removed;
   backlog pruning is a separate cleanup.