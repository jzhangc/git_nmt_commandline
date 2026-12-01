# DEV prompts

## data transformation updates

**planning:**
Assess the code base and come up with a plan to move the data transformation code (e.g. R_files/input_data_process_2d.R, R_files/input_data_process.R) after train/test split. This is to avoid data leakage and ensure that the data transformation is done only on the training set and then applied to the test set.

implement the plan.  

save a session summary to /docs. This will help in understanding the flow of data and how the transformations are applied.

**update AGENTs.md and project_workflow figure:**
based on the latest changes (context: session summaries under docs/) , update the docs/project_workflow figure, and AGENTS.md

Update the /project_workflow figure for the following: (1) fix some texts in the text boxes that contain html tags, (2) the graph looks pretty messy: cleanup the layout. 

save a session summary to /docs. This will help in understanding the flow of data and how the transformations are applied.  

**update zscore and minmax transformation behavior:**
update the zscore and minmax transformation behavior as following: (1) the order of the transformation should be zcore -> minmax. (2) remove the warning message when both zscore and minmax are applied: "minmax_norm=TRUE, zscore_standardization=TRUE: equivalent to zscore_standardization=TRUE only." (3) update the transformation behavior in the config_template_for_classification and config_template_for_regression. 

Based on the final plan, please write a session summary to /docs, and a thorough and detailed instruction (i.e. prompt) as part of the summary. This will help in implementing on a dependency level. 

**debug and update the data transformation code for train_class.sh:**
RBioFS and e1071mc have all updated with leakage-proof and group aware data handling. Test if the current train_class.sh is now completely leakage-proof and group aware. If not, debug and update the data transformation code to ensure that it is leakage-proof and group aware. USE subagents to delegate and offset context piling. When done, export a session summary to /docs. This will help in understanding the flow of data and how the transformations are applied.

**debug and update the data transformation code for connectivity_ml.sh:**
train_class.sh has been updated to be leakage-proof and group aware. Test if the current connectivity_ml.sh is now completely leakage-proof and group aware. If not, debug and update the data transformation code to ensure that it is leakage-proof and group aware. USE subagents to delegate and offset context piling. When done, export a session summary to /docs. This will help in understanding the flow of data and how the transformations are applied. References session summary: docs/session_20261128_leakage_group_awareness.md

**-u and -k options for train_class.sh and connectivity_ml.sh:**
Now that the leakage-proof and group aware data transformation code is implemented, assess if the -u and -k options are functionally the same. If so, move -k as decremented option and -u as the main option. In this case, -k option is only there for compatibility. Update the help documentation (i.e. -h, --help), and add a WARNING message if users use the deprecated -k option and explain briefly why -k is deprecated. If not, keep both options. Use sub-agents to delegate and offset context piling. When done, export a session summary to /docs. This will help in understanding the flow of data and how the transformations are applied.

**version bump:**
Update the version number in zzz to 0.5.x-20261201. Update README.md to reflect this version number and IF NEEDED, its content. Finally, commit and push to the nightly branch. 

## documentation updates

**session summary file naming convention:**
Rename all the session summary files under docs/ to follow the naming convention: docs/session_<YYYYMMDD>_<topic>.md. For example, docs/session_20261128_leakage_group_awareness.md.