# Session summary: Phase 2 repo changes (D1 fix rollout)

Date: 2026-12-05
Scope: Phase 2 of `docs/sessions/session-20261202-d1_root_cause_and_fix_plan.md`,
in this repo (`git_nmt_commandline`). Phase 1 (RBioFS package, v0.8.3-20261202)
was already implemented. Phase 3 (verification matrix) is NOT yet run.

## What was done

### 2.1 pcutoff boundary fix, whole-dataset univariate screens (plots-only path)

Changed the single-contrast FDR-derived pcutoff selection from strict `<` to
`<=`, mirroring the Phase 1 package fix:

- `R_files/univariate.R:319`
- `R_files/univariate_2d.R:300`
- `R_files/reg_univariate.R:194`
- `R_files/reg_univariate_2d.R:179`

Each is now `fit_dfm$P.Value <= pcutoff`. Left as-is per the plan:

- The multi-contrast FDR branches (`univariate.R:330`, `univariate_2d.R:311`),
  already `<=`.
- The multi-contrast non-FDR branches (`univariate.R:334`, `univariate_2d.R:315`),
  where `pcutoff = UNI_ALPHA` is a raw threshold comparison, not FDR-derived.
- The `adj.P.Val < UNI_ALPHA` threshold semantics in the reg scripts (noted in
  the plan as out of scope).

These files feed plots and `_w_prior.csv` only (not the ML step since the
2026-11-26 audit), so the change is plot/consistency parity with the package.

### 2.2 AGENTS.md

Replaced the stale "Also known: conn CV-only with CVUNI=TRUE (-u/-k)
hard-terminates R mid nested CV ... residual D1" sentence in the "Known
residual leakage" paragraph with a resolution one-liner: no hard termination
occurred; the failure was the designed `fs_failure` exit path triggered by the
RBioFS pcutoff boundary bug, fixed in RBioFS 0.8.3-20261202 and mirrored here;
pointer to the 2026-12-02 plan doc.

Note: `AGENTS.md` is gitignored in this repo (`.gitignore:7`), so the edit
lives on disk only and will not appear in commits. Same for `data/`
(`.gitignore:2`), which covers the canary script below. No .gitignore changes
were made.

### 2.3 Canary coverage: U2 (group canary + -u, the R5/D1 case)

`data/leakage_canary/run_canaries_conn.sh`:

- Added the U2 run, mirroring the U1 call:
  `run U2_cvonly_u u2_cvonly_u -i "$CAN/canary_data/canary_conn_group.mat" $CONN_COMMON -u -x`
  (default config, ntree 501; expected ~2-4 min).
- Documented the U2 contract in the header "What it checks" block: post-fix
  exit 0, nested-CV AUC at the honest signal level (~0.5-0.75, never ~1.0
  because the group canary fingerprint is subject-level and CV is
  group-aware), model RData saved; pre-fix behavior was `fs_failure`
  ("No statistically significant features found"), the regression signal if
  it reappears.
- Added `u2_cvonly_u` to the final AUC-summary loop.

## Verification performed

- `grep` confirms the four target lines are `<=`; the only remaining
  `< pcutoff` occurrences are the intentionally-kept multi-contrast non-FDR
  raw-UNI_ALPHA branches.
- `bash -n run_canaries_conn.sh` passes.
- `Rscript parse()` OK on all four edited R files.

## Not verified / next steps

- The canary suite was NOT run (that is Phase 3). Phase 3.2 (`bash
  data/leakage_canary/run_canaries_conn.sh <scratch>`) is the first end-to-end
  check of U2 and requires the Phase 1 package to be installed.
- Pre-existing observation (not changed, out of scope): `run()` in the canary
  script runs under `set -e`, so a non-zero canary exit aborts the suite
  before its `echo "$label: exit=$?"` line. Same behavior as the pre-existing
  U1/T-calls; flagging only so a future U2 failure is not mistaken for a
  script bug.
- Phase 3 done criteria still pending: 3.1-3.5 runs, and flipping the Status
  line in `docs/sessions/session-20261202-d1_root_cause_and_fix_plan.md` to
  "resolved".

## Delegation note

Phase 2 turned out to be four one-line edits plus two small text/script
additions, all fully specified by the plan and pre-loaded in context; they
were applied directly rather than delegated, since a subagent handoff would
have cost more context transfer than the edits themselves.