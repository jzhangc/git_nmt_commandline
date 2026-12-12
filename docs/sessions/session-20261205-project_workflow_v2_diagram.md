# Session summary: project workflow diagram v2

Date: 2026-12-05
Scope: rebuild the project workflow flowchart to reflect the repo state after
the 2026-11-30 leakage/`-k`-deprecation commits and the 2026-12-02/05 D1 fix
(phases 1-3), and clean up the layout for publication. The original
`docs/project_workflow.dot` / `.svg` were left untouched; everything new lives
under the `_v2` name.

## Deliverables

- `docs/project_workflow_v2.dot` — new graphviz source.
- `docs/project_workflow_v2.png` — 200 dpi raster (`dot -Tpng -Gdpi=200`),
  3320 x 3714 px.
- `docs/project_workflow_v2.svg` — vector version for print insertion
  (`dot -Tsvg`).
- Note: the task text referenced `docs/project_workflow.png`, but no PNG ever
  existed in `docs/`; the tracked artifacts were the `.dot` and `.svg`. The v2
  set adds the PNG as the first raster export.

## Engine and layout changes (requirement 4)

The original file already used `dot` (no engine was specified, so graphviz
defaulted to it); v2 keeps the hierarchical `dot` engine, which is the right
choice for a stage-ordered pipeline (`neato`/`fdp`/`sfdp` force-directed
layouts scatter nodes; `twopi`/`circo` impose radial/circular geometry that
does not fit a numbered pipeline). The publication-readiness comes from
explicit structure instead of engine choice:

- Four numbered clusters (1 Input processing, 2 Univariate, 3 Training,
  4 Prediction) with colored borders and left-justified labels, plus a
  bottom reference row for the shared helper and the status note.
- `newrank=true`, tuned `nodesep`/`ranksep`/`pad`, one invisible
  `pred -> helper` edge to anchor the reference row below the flow.
- Annotations that do not carry data flow (`ml -> cvnote`, the univariate
  branch) use dashed edges with `constraint=false` where they must not
  disturb ranking.
- Attempted `splines=ortho` first; graphviz 14.1.2 drops edge labels on
  orthogonal edges ("Orthogonal edges do not currently handle edge labels")
  and rejects cluster head targets, so the final file uses `splines=spline`.
  Do not switch to ortho without re-checking labels.

## Text fixes in HTML-label boxes (requirement 1)

- `&#8789;` ("≕", "identified with") replaced by plain "and" / commas in the
  input-processing and ML/CV node labels; the glyph was not rendering as
  intended and read as an artifact.
- The graph title embedded a `<FONT FACE="Helvetica">docs/project_workflow.svg</FONT>`
  line (a stale self-reference to the v1 file name). Replaced by a clean
  three-row title table: title, one-line principle, and a
  "v2, 2026-12-05, generated from docs/project_workflow_v2.dot" footnote.
- The `raw -> ml` edge label used a quoted string containing `<BR/>`, which
  rendered the tag as literal text. Converted to an HTML label
  (`label=<<FONT ...>...</FONT>>`) so the three lines actually break.

## Content updates to reflect latest repo changes

- `-u` / `-k`: the `raw -> ml` edge now states "-u: univariate screening runs
  INSIDE each nested CV fold; -k is a deprecated alias of -u", matching the
  2026-11-30 deprecation (scripts print a WARNING for `-k`; `KFLAG` is gone).
  Verified against `scripts/sys_init_class_2d.sh:121-125` and
  `scripts/sys_init_reg_conn.sh:188-192`.
- CV-only note rewritten: the old text ("global fit on whole set, existing CV
  numbers preserved") was stale. New text describes the current behavior:
  group-aware nested and final CV via `group_aware_svm_cv()` with sampleid
  groups intact; final model trained on all data with a whole-set transform
  whose `dat_transform_param` is persisted for prediction.
- Helper node now lists `group_aware_svm_cv` alongside the four other
  functions in `R_files/dat_transform.R`.
- New status note (2026-12-05): classification path fully leakage-proof and
  group-aware; D1 pcutoff boundary bug resolved (RBioFS 0.8.3-20261202,
  mirrored in `R_files/univariate*.R`); residual: regression nested CV is
  still row-level (group-awareness pending). Sources:
  `docs/sessions/session-20261205-phase3_verification_matrix.md` (all Phase 3 criteria
  met, D1 resolved end-to-end) and the "Known residual leakage" paragraph in
  AGENTS.md.
- Univariate node: `&nbsp;`-induced double space cleaned; wording kept
  ("config: uni_analysis=TRUE", "NOT fed to the ML step since the 2026-11-26
  audit"), which remains accurate.

## Verification

- `dot` renders the file with no warnings (an earlier revision warned about
  ortho edge labels and a bad cluster head target; both were fixed before the
  final render).
- Visual inspection of the 200 dpi PNG: no overlapping nodes or edge labels,
  no canvas-crossing edges, clusters aligned, title centered.
- Layout iterations: v1 of the new file still had the notes floating in the
  top-right with long dashed edges and a literal `<BR/>` label; the final
  version moved the CV-only note inside the training cluster and merged the
  helper + status note into a single bottom row.

## Not verified / caveats

- The transform order question (zscore-then-minmax per
  `docs/dev_rompts.md` "update zscore and minmax transformation behavior")
  was deliberately NOT put on the diagram: `R_files/dat_transform.R`
  currently applies minmax first, then zscore (lines 21-27), so any order
  claim would be wrong or contentious. If that behavior changes, update the
  `fit_dat_transform` node text and this file's note.
- The regression row-level nested-CV caveat is a point-in-time statement
  (2026-12-05); flip or remove it once `group_aware_svm_cv()` is applied to
  the regression path.
- Old `docs/project_workflow.dot`/`.svg` intentionally unchanged per
  requirement 5; if v2 is accepted as canonical, a follow-up should point
  AGENTS.md's "Reference" bullet at the v2 files.