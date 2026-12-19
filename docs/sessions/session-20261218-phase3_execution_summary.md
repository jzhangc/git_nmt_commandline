# Session 2026-12-18/19 — Phase 3 execution summary: prediction-path correctness and UX

## Metadata

- **Repo / branch:** `git_nmt_commandline`, `nightly`. Nothing pushed (per the plan).
- **Spec:** `docs/sessions/session-20261218-phase3_prediction_path_correctness_fix_plan.md` (maintainer-signed D1-D7), Phase 3 of `docs/sessions/session-20261215-classification_bug_fix_roadmap.md`, findings from `docs/sessions/session-20261215-classification_bug_assessment.md`.
- **Execution model:** single ordered implementer (the plan's §3 explicitly allows this over per-step subagents); plan verification done by direct read of every anchor before the first edit.
- **Span:** started 2026-12-18, completed 2026-12-19 (long training runs; final smoke re-run recorded in §4).

## 1. What was verified before implementing

Every line anchor in the plan's §1/§4 was re-confirmed against the working tree
(`ab5cf2c` + the D4 re-gate diff): the dead sentinel tests in both pred shells, the
swapped help files, the uninitialized `AFLAG`, the message typos, the unvalidated `-p`,
the unconditional `DAT_PROCESS_CONFIG$` derefs and silent transform-skip guards in both
`pred_dat_process*.R`, the CSV-order feature subset in `pred_classif.R`, the unchecked
`merge_rdata` status, and the missing `quit()` after `contrast_none_existent`. D7 was
confirmed by reading the four model writers' save-list construction: all persist
`svm_rf_selected_features` in the same order used to build the model matrix. The opt-out
arg arithmetic was confirmed (`--save` occupies args[6]/args[7]; the new flag lands at
args[7]/args[8]). The plan was judged sound and implemented as written.

## 2. What was implemented (commits, in order)

| Commit | Batch | Findings |
|---|---|---|
| `292477b` | pre (D3) | D4 re-gate tree committed first; `docs/dev_prompts.md` left unstaged |
| `9e2a5ea` | docs (DV1) | the Phase 3 plan document itself |
| `69aae3c` | 0 + 3a | PC1-PC6 canaries + S-M1, S-M2, S-H2, S-L2, S-L4 |
| `cfaee4d` | 3a harness fix (DV2) | PC4 `-o` dirs isolated per sub-run |
| `612e59e` | 3c | R-M11 reindex by model feature order + subset `drop=FALSE` |
| `c724a30` | 3e | inert `newdata_centre_scale` knob removed (M-F5/R-M10) |
| `50d3d58` | 3b | transform provenance decision table + `allow_untransformed_pred` (M-F10/R-M14) |
| `93c41e9` | 3d | `merge_rdata` exit status (S-M8) + contrast sentinel `quit()` (R-L1) |
| `825a318` | 3b fix (DV4) | `DAT_PROCESS_CONFIG` read moved after `load()` |
| `761cace` | 3c completion (DV3) | `x[i, , drop = FALSE]` at all four predict-loop slice sites |

Deviations DV1-DV4 are detailed in the plan's §10.4. The two substantive ones: N-P3-1
turned out to be **two** drops deep (subset + per-sample slices), and the first 3b
implementation read `DAT_PROCESS_CONFIG` before `load()` (caught by the plan's own §4.5
manual NOTE-branch check before it could contaminate anything else).

## 3. Red baselines (all six PC entries red on the pre-fix tree)

Executed from a git worktree pinned at the pre-fix HEAD (`9e2a5ea`) so the main tree
stayed editable. Every entry matched its §5 prediction; two were **worse** than predicted:
PC4c and PC6 pre-fix exited **0** (false successes), not downstream failures. PC6 means
the pre-fix pipeline completed a full training run on a contrast whose groups do not
exist in the data. Evidence archived in session temp (`/tmp/pc3_red_evidence/`); the
verdict table is in the plan's §10.2.

## 4. Green verification (final tree)

- **Canary suite** (`run_canaries.sh`): rc=0, zero FAILs — G1, G2, T1, T2 (incl. both
  `verify_transform_fit.R` checks), U1, RG1-RG3, GC1-GC7 all PASS.
- **Smoke suite** (first full run on the fixed tree): P1-P5, P0, PC2-PC6 PASS; PC1 failed
  only on PC1b, which predates the DV3 fixup (`761cace`); PC1b re-verified green directly.
- **Smoke suite re-run on the final tree** (post-`761cace`, the recorded gate run):
  rc=0, **12/12 PASS** (P1-P5, P0, PC1-PC6).
- **Manual checks:** NOTE-branch (both flags FALSE → `dat_transform_param = NULL` →
  predict proceeds with the NOTE message, exit 0); old pred-config still setting
  `newdata_centre_scale` sources and runs (exit 0); `data_subset.csv` values identical to
  pre-fix when aligned by column name (only the intended model-order change differs);
  `bash -n` clean on all touched shells; `parse()` clean on all touched R files; grep gate
  for knob names clean outside `z_legacy/`+`docs/`.
- Not re-run (outside the gate's suite list): `run_canaries_conn.sh`,
  `run_canaries_conn_reg.sh`; the D4 perm canary (manual one-off; Phase 3 touched no
  perm-warning code). Rationale in the plan's §10.5.

## 5. Acceptance gate result

**PASS.** All eight gate items satisfied (§6/§10 of the plan document): permuted-column
identity, loud provenance failure + opt-out, conn `-a` validation, help/CLI parity,
full-suite green (smoke 12/12 + canaries rc=0), red baselines recorded, syntax/parse
clean, and end-to-end train+predict in regular FS, `-l`, and conn modes.

An independent read-only code review of `ab5cf2c..HEAD` (delegated subagent) found no
blockers or majors and signed off D1-D7 as implemented. Its M1/M2/N1 findings were
applied as a post-gate hardening commit (explicit TRUE/FALSE opt-out parse with a
descriptive error; PC2a-opt grep tightened to the R warning fragment; `local
merge_status`), each re-verified after the change (NOTE branch, malformed-value error,
PC2 green). M3/N2/N3/N4 are recorded in the plan's §10.7 without code changes.

## 6. Bookkeeping completed

- Plan §10 execution addendum (red baselines, per-batch verification, deviations).
- Assessment addendum appended to `session-20261215-classification_bug_assessment.md`
  (R-M11 CONFIRMED via package deparse; N-P3-1 recorded incl. its two-drop nature;
  R-L1 filing correction + the false-success observation).
- README ICEBOX entries: prediction module (feature-order matching, single-feature
  predict, transform provenance + `allow_untransformed_pred`, knob removal, CLI hygiene)
  and Other (`merge_rdata` status, contrast sentinel, PC1-PC6 canaries). No version bump
  (not requested; ICEBOX is the documented home for unreleased changes).
- This session summary (not tracked in the README version history, per convention).

## 7. Caveats / follow-ups

- `data_subset.csv` column order now follows the model's feature list; downstream
  consumers that (incorrectly) relied on CSV order will see reordered columns. Values per
  column name are unchanged.
- The opt-out warning path (`allow_untransformed_pred=TRUE`) is covered by PC2a-opt; the
  legitimately-untransformed NOTE path was verified manually (§4) because no committed
  canary trains a both-flags-FALSE model.
- Repeated sampleids in a prediction batch remain an unassigned defect (Phase 1 addendum),
  out of Phase 3 scope, unchanged.
- Migration caveat (review M4): a pre-existing pred-config that does NOT set
  `allow_untransformed_pred` now trips the all-or-nothing completeness check and falls
  back to ALL default prediction settings (with the pre-existing "variables missing"
  warning). Users with custom pred-configs should add `allow_untransformed_pred=FALSE`.
- A present-but-flagless `DAT_PROCESS_CONFIG` (hand-edited merge) lands in the NOTE
  branch; the D1 table is silent on that middle case (review M3). Candidate unassigned
  defect if it ever materializes in practice.
- Out-of-scope items from the plan §7 were not touched; the `-p` validation gap in the
  four **training** sys_init files remains a Phase 6 item (recorded in §10 of the plan).