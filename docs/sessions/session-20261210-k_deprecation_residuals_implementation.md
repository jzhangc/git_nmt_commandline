# Session summary: `-k` deprecation residuals — implementation (conn-regression canary + stale-wording cleanup)

Date: 2026-12-10
Task: verify the recommendation prompt in
`docs/sessions/session-20261210-k_deprecation_residuals_assessment.md`, then implement
it (TASKs 1-4), test thoroughly, and export this summary.

## 1. Prompt verification (pre-implementation audit)

Every checkable claim in the assessment was verified against the live tree
before implementation:

| Claim | Verified |
|---|---|
| TASK 1 plumbing exists: `connectivity_ml_reg.sh` receives the response via `-y` (`Y_VAR`), passed to `reg_input_dat_process.R` at line 34; `-y` mandatory (`scripts/sys_init_reg_conn.sh:223`) | yes — no STOP condition; the conn-reg script has no `-c` flag, so the canary common args omit it |
| Gap A real: `run_canaries_conn.sh` drives only `connectivity_ml.sh` (line 46); no conn-regression canary anywhere | yes |
| 2D regression canary exists: RG1-RG3 entries (`run_canaries.sh:70-75`), RMSE summary block (`:91-96`), `canary_reg_group.csv` design (`make_canaries.R:100-124`) | yes |
| Live `-k` semantics to mirror: `scripts/sys_init_class_2d.sh:120-131` (WARNING + `UFLAG=0; CVUNI=TRUE`), help wording `src/help_var_class_2d:19-20` | yes |
| Stale-wording inventory: `data/test_util.sh` lines 35/73/167-171/195-196; `data/docs/index.html` + `NMT_interactional.html` at the 7 cited spots | yes, all line numbers matched |
| Residual lists to annotate: `docs/sessions/session-20261130-k_option_deprecation.md:184-187`, `docs/dev_prompts.md:79-80` | yes |

The prompt was implementable as written (Option A for `test_util.sh`, no
`.gitignore` change, Observation C deferred).

## 2. What was implemented

### TASK 1 — regression connectivity canary (Gap A)

- `data/leakage_canary/make_canaries_conn.R`: added a 4th dataset
  `canary_conn_reg_group.mat` + `annot_conn_reg.csv` (columns `sampleid`,
  `score`). Design mirrors 2D Canary 4 on the conn geometry: 40 subjects x 4
  slices; y = per-subject random effect sd 1 + within-slice noise sd 0.25;
  edges 1:16 = the same random 16-bit binary subject fingerprint; edge 17 =
  `F_sig` (slice-level noise, no signal by design); edges 18:120 noise.
  Inserted after the uk canary so the RNG stream of the three pre-existing
  datasets is unchanged — verified: regenerated arrays are numerically
  identical across runs (only the MAT-file header timestamp differs), and
  `annot_conn.csv` / `nodes_conn.csv` are byte-stable.
- New `data/leakage_canary/run_canaries_conn_reg.sh`: RG1R (`-l -x`), RG2R
  (`-u -x`), RG3R (regular), driving `connectivity_ml_reg.sh`, with the
  RMSE summary block copied from `run_canaries.sh:91-96` and a header
  documenting the honest (~1.03) vs leak (~0.25) RMSE levels.

### Two live bugs found by the new canary (fixed, user-approved)

**Bug 1 (this repo): `scripts/sys_init_reg_conn.sh` getopts string was
missing `l` and `x`.** Every `connectivity_ml_reg.sh -l ...` / `-x ...`
invocation died with "ERROR: Invalid option". The `l)` / `x)` case handlers
and `LFLAG`/`XFLAG` initialisation existed; getopts simply never recognised
the flags. All sibling initialisers (`sys_init_class_2d.sh`,
`sys_init_class_conn.sh`, `sys_init_reg_2d.sh`) include `kuxl`. Fixed:
`getopts ":kup:i:a:s:y:n:d:r:m:o:"` -> `":kuxlp:i:a:s:y:n:d:r:m:o:"`
(now identical in shape to `sys_init_reg_2d.sh` plus the conn `-n/-d/-r`
args). This means the regression-conn pipeline's nofs and CV-only modes were
broken for all users — exactly the coverage hole (Gap A) the assessment
predicted.

**Bug 2 (`e1071mc` package): `.svm_mc_group_folds_greedy()` could leave
folds empty** (fixed in `~/Documents/git_repo/e1071mc`, version bumped
1.7-18 -> 1.7-19, reinstalled; user-approved).

Root-cause chain (evidence-backed, see section 3):

1. Group-aware inner tune CV (`tune.control(sampling="cross", cross=10,
   sampleIds=...)`) assigns groups via `.svm_mc_group_folds_greedy()`:
   groups sorted by descending group-mean y, each placed in
   `which.min(fold_sums)`.
2. With signed group means, once a fold's running sum goes negative,
   `which.min()` keeps re-selecting that same fold for every remaining
   group; folds still at sum 0 are never selected again -> **empty folds**
   whenever fewer than `k` groups have positive mean y. Monte-Carlo at
   29 groups / k=10 with N(0,1) group means: ~0.9% of calls affected.
3. In `tune()`: `perm.ind[-x]` with `x = integer(0)` (empty fold) evaluates
   to `integer(0)` (a zero-length subscript is zero-length regardless of
   sign) -> the fold is fitted on `numeric(0)`.
4. `svm(numeric(0), ...)` yields `tot.nSV = 0`, `coefs = NULL`;
   `e1071::predict.svm` throws `"Model is empty!"`; foreach wraps it as
   `task 4 failed`; RBioFS surfaces `fs_failure`; no model RData is saved;
   `connectivity_ml_reg.sh` exits 1.

Fix (minimal, behaviour-preserving): after the greedy pass, if any fold is
empty, move the least balance-impacting group (smallest `|group mean|`) from
the most loaded fold into each empty fold. The repair only triggers when the
greedy pass actually left a fold empty, so all previously-working assignments
are bit-identical (unit-tested: 4954/4954 covered draws identical, 46/46
repaired draws fully covered, 0 empty-fold failures over 5000 adversarial
draws). Files: `R/e1071mc_cv_fold.R` (function + header comment),
`inst/NEWS.Rd` (1.7-19 entry), `DESCRIPTION` (version bump). No commit
(policy: commit only on request; the e1071mc working tree carries the change).

Note: RBioFS's README update-log records "e1071mc master bumped to 1.7-18";
the installed build is now 1.7-19. Updating that README line was left
untouched (out of scope; flagged here).

### TASK 2 — `data/test_util.sh` aligned (Option A)

- Help text: `-k`/`-u` lines replaced with the live
  `src/help_var_class_2d:19-20` wording (DEPRECATED alias / in-fold
  screening).
- `k)` case: now prints the exact deprecation WARNING from
  `scripts/sys_init_class_2d.sh:125` to stderr and sets `UFLAG=0;
  CVUNI=TRUE`; the `KFLAG=1` default line deleted; the mutual-exclusion
  check block ("Set either -u or -k, but not both") deleted.
- `bash -n` passes; zero `KFLAG` / "mutually exclusive" / "Set either"
  references remain in the file. `data/z_archive/` untouched (its hits are
  expected and stay).

### TASK 3 — `data/docs/index.html` + `NMT_interactional.html` patched

All 7 cited spots replaced in both files with the exact replacement text
from the prompt (univariate node subtitles, `_w_prior.csv` output card
description, output-4 detail card Purpose + Usage, `univariate.R` Condition
+ Outputs, `univariate_2d.R` Condition). Grep proofs: no "skips univariate"
/ "used for downstream ML training" / "-k skip" / "feature subset" /
"mutually" remain. JS syntax validated with `new Function()` on the extracted
`<script>` blocks: both files parse OK.

Adjacent pre-existing corruption fixed (required for the JS-syntax gate):
`NMT_interactional.html` line 1183 (output-5 detail card) carried a stray
`</p>` after the closing `}` of the object literal, which made the whole
script block fail to parse (the interactive doc was broken in the browser
before this session). Removed the stray tag to match the clean
`index.html` structure. The "Selected features from rRF-FS" phrase in the
SVM-model RData card was left as-is: it accurately describes model contents
and is not part of the `_w_prior.csv` residual list.

### TASK 4 — documentation hygiene (Gap B)

- `docs/sessions/session-20261130-k_option_deprecation.md`: annotated the two residual
  bullets with a "Residual status update (2026-12-10)" block (2D canaries
  2026-12-06; conn-regression canaries 2026-12-10; stale wording resolved;
  the getopts bug noted). History kept as written.
- `docs/dev_prompts.md`: the two "misc fixes from session 20261130" bullets
  marked `[DONE 2026-12-10]` with pointers (annotated, not pruned).

## 3. Evidence for the e1071mc diagnosis

- Reproduced deterministically with a script replicating `reg_ml_svm.R`'s
  exact seed (random_state=1), split (128 rows / 32 subjects), transform, and
  `rbioClass_svm_ncv_fs_v3` args; an instrumented `predict.svm` captured the
  failing model: `type=3, cost=2^-10, gamma=grid-min, tot.nSV=0,
  coefs=NULL`, with `sys.calls()` showing
  `svm(x = numeric(0), y = numeric(0), ...)` fed from
  `train.x[train.ind[[sample]], ]` — i.e. a 0-row tune-CV training fold.
- R semantics check: `1:10[-integer(0)]` has length 0.
- Greedy-assigner replay: 19/2000 draws (0.9%) produced >=1 empty fold at
  29 groups / k=10.
- Scope control: 2D RG1 (RMSE 1.1603) and 2D RG3 (RMSE 1.2044) re-runs both
  passed bit-identically to their 2026-12-06 recorded values on the same
  RBioFS build, ruling out a package-wide or repo-wide regression; the
  failure was specific to the conn canary's unlucky fold draw.

## 4. Test results (all runs 2026-12-10)

| Check | Result |
|---|---|
| `bash -n`: `run_canaries_conn_reg.sh`, `test_util.sh`, `sys_init_reg_conn.sh` | pass |
| e1071mc assigner unit tests (5000 adversarial draws; 4954 identical-when-covered; end-to-end `.svm_mc_assign_folds`) | pass (0 empty folds; 0 changed-when-covered) |
| `R CMD INSTALL` e1071mc 1.7-19 + installed-build behavioural check (2000 draws, 0 empty) | pass |
| New conn-reg suite `run_canaries_conn_reg.sh` (all 3 entries) | **RG1R exit 0, RMSE 0.9773; RG2R exit 0, RMSE 0.9288; RG3R exit 0, RMSE 1.0368** — all at the honest level (sample y sd 0.936), far from the ~0.25 leak level; `Group-aware CV folds: ON (sampleid-level)` in all three |
| 2D RG1 recheck (`train_reg.sh ... -l -x`), pre-e1071mc-fix | exit 0, RMSE 1.1603 (identical to 2026-12-06) |
| 2D RG3 recheck (regular mode), pre-e1071mc-fix | exit 0, RMSE 1.2044 (identical to 2026-12-06) |
| HTML JS syntax (node `new Function` on script blocks, both files) | pass |
| Repo-wide greps: no "mutually exclusive" / "Set either -u or -k" outside `z_archive`/`z_legacy` (only quoted strings inside the assessment doc); no stale `-k`/`_w_prior.csv` wording in `data/docs/*.html` | pass |

| 2D RG1 recheck **post**-e1071mc-fix (1.7-19), final shared-path gate | exit 0, RMSE 1.1603 / 0.2791 / 0.0883 — bit-identical to the pre-fix value, confirming the repair is inert when the greedy pass already covers all folds |

## 5. Decisions, deviations, and deferred items

- User-approved deviations from the prompt's "do not change any live entry
  script" constraint: (1) the `sys_init_reg_conn.sh` getopts fix, (2) the
  `e1071mc` fold-assigner fix + reinstall. Both were root-cause fixes for
  bugs the new canary exposed; the canary was not weakened.
- `NMT_interactional.html:1183` stray-`</p>` fix: adjacent pre-existing
  corruption, fixed because the prompt's verification gate (valid JS syntax)
  cannot pass otherwise.
- Deferred (unchanged from the assessment): versioning `data/leakage_canary/`
  via a `.gitignore` negation (Observation C); automated pass/fail thresholds
  in the canary suites; deleting `test_util.sh` (Option B).
- No git commits in either repo (policy: commit only on request). Changed
  files in this repo: `scripts/sys_init_reg_conn.sh`,
  `docs/sessions/session-20261130-k_option_deprecation.md`, `docs/dev_prompts.md`,
  plus gitignored local files under `data/`. Changed files in `e1071mc`:
  `R/e1071mc_cv_fold.R`, `inst/NEWS.Rd`, `DESCRIPTION`.