#!/usr/bin/env bash
# Name: connectivity_ml_reg.sh
# Description: A shell script application for automated machine learning analysis for MEG connectivity data
# Note: in Shell, 0 is true, and 1 is false - reverted from other languages like R and Python

# ------ variables ------
# load utils and zzz config file
start_t=`date +%s`
APP_NAME="connectivity_ml_reg.sh"
source ./zzz
source ./src/global_var
source ./src/help_var_reg_conn
source ./src/utils
source ./scripts/sys_init_reg_conn.sh

# --- dependency file id variables ---
# file arrays
# bash scrit array use space to separate
R_SCRIPT_FILES=(reg_input_dat_process.R reg_univariate.R reg_ml_svm.R reg_plsr_val_svm.R reg_ml_svm_nofs.R cv_reg_ml_svm.R cv_reg_ml_svm_nofs.R cv_reg_plsr_val_svm.R)


# ------ system check ------
source ./scripts/sys_check.sh


# ------ config loading ------
source ./scripts/config_init_reg.sh


# ------ read input files ------
# -- input mat and annot files processing --
echo -e "--------------------- source script: reg_input_dat_process.R ---------------------\n" >>"${OUT_DIR}"/LOG/processing_R_log_$CURRENT_DAY.log
r_var=`Rscript ./R_files/reg_input_dat_process.R "$RAW_FILE" "$MAT_FILENAME_WO_EXT" \
"$ANNOT_FILE" "$SAMPLE_ID" "$Y_VAR" \
"${OUT_DIR}/OUTPUT" \
"$minmax_norm" "$zscore_standardization" \
--save 2>>"${OUT_DIR}"/LOG/processing_R_log_$CURRENT_DAY.log \
| tee -a "${OUT_DIR}"/LOG/processing_shell_log_$CURRENT_DAY.log`
echo -e "\n" >> "${OUT_DIR}"/LOG/processing_R_log_$CURRENT_DAY.log
echo -e "\n" >> "${OUT_DIR}"/LOG/processing_shell_log_$CURRENT_DAY.log  # add one blank lines to the log files
group_summary=`echo "${r_var[@]}" | sed -n "1p"` # this also serves as a variable check variable. See the R script.
if [ "$group_summary" == "none_existent" ]; then  # use "$group_summary" (quotations) to avid "too many arguments" error
	echo -e "${COLOUR_RED}\nERROR: -s or -y variables not found in the -a annotation file. Program terminated.${NO_COLOUR}\n" >&2
	exit 1
elif [ "$group_summary" == "unequal_length" ]; then
	echo -e "${COLOUR_RED}\nERROR: annotation file failed to match mat file sample length (third dimension value). Program terminated.${NO_COLOUR}\n" >&2
	exit 1
elif [ "$group_summary" == "na_values" ]; then
	echo -e "${COLOUR_RED}\nERROR: NAs found in the annotation file. Program terminated.${NO_COLOUR}\n" >&2
	exit 1
elif [ "$group_summary" == "single_value" ]; then
	echo -e "${COLOUR_RED}\nERROR: only single value detected in the outcome variable of the annotation file. Program terminated.${NO_COLOUR}\n" >&2
	exit 1
elif [ "$group_summary" == "non_numeric_y" ]; then
	echo -e "${COLOUR_RED}\nERROR: the outcome variable (-y) in the annotation file is not numeric. Regression requires a numeric response (continuous or ordinally encoded). Encode categorical responses numerically, or use the classification pipeline instead. Program terminated.${NO_COLOUR}\n" >&2
	exit 1
fi
mat_dim=`echo "${r_var[@]}" | sed -n "2p"`  # pipe to sed to print the first line (i.e. 1p)

# -- check files and display --
echo -e "\n"
echo -e "Input files"
echo -e "=========================================================================="
echo -e "Input data files"
echo -e "\tFile name: ${COLOUR_GREEN_L}$MAT_FILENAME${NO_COLOUR}"
echo -e "$mat_dim"
echo -e "\nSample metadata"
echo -e "\tFile name: ${COLOUR_GREEN_L}$ANNOT_FILENAME${NO_COLOUR}"
echo -e "$group_summary\n"
echo -e "Data transformed into 2D format and saved to file: ${MAT_FILENAME_WO_EXT}_2D.csv"
dat_2d_file="${OUT_DIR}/OUTPUT/${MAT_FILENAME_WO_EXT}_2D.csv"
check_file "$dat_2d_file" "Data processing failed. Program terminated."
echo -e "Data processing configuration saved to file: ${MAT_FILENAME_WO_EXT}_data_processing_config.RData"
dat_process_config_file="${OUT_DIR}/OUTPUT/${MAT_FILENAME_WO_EXT}_data_processing_config.RData"
check_file "$dat_process_config_file" "Data processing configuration file not found. Program terminated."
echo -e "=========================================================================="


# ------ univariant analysis ------
echo -e "\n"
echo -e "Unsupervised learning and univariate anlaysis"
echo -e "=========================================================================="
echo -e "Processing data file: ${COLOUR_GREEN_L}${MAT_FILENAME_WO_EXT}_2D.csv${NO_COLOUR}"
echo -en "Unsupervised learning and univariate anlaysis..."
echo -e "--------------------- source script: reg_univariate.R ---------------------\n" >>"${OUT_DIR}"/LOG/processing_R_log_$CURRENT_DAY.log
r_var=`Rscript ./R_files/reg_univariate.R "$dat_2d_file" "$MAT_FILENAME_WO_EXT" \
"${OUT_DIR}/OUTPUT" \
"$log2_trans" \
"$htmap_textsize_col" "$htmap_textangle_col" \
"$htmap_lab_row" "$htmap_textsize_row" \
"$htmap_keysize" "$htmap_key_xlab" "$htmap_key_ylab" \
"$htmap_margin" "$htmap_width" "$htmap_height" \
"$uni_fdr" "$uni_alpha" "$uni_fold_change" \
"$sig_htmap_textsize_col" "$sig_htmap_textangle_col" "$sig_htmap_textsize_row" \
"$sig_htmap_keysize" "$sig_htmap_key_xlab" "$sig_htmap_key_ylab" \
"$sig_htmap_margin" "$sig_htmap_width" "$sig_htmap_height" \
"$NODE_FILE" \
"$NODE_ID" "$REGION_NAME" \
"$uni_analysis" \
--save 2>>"${OUT_DIR}"/LOG/processing_R_log_$CURRENT_DAY.log \
| tee -a "${OUT_DIR}"/LOG/processing_shell_log_$CURRENT_DAY.log`
echo -e "\n" >> "${OUT_DIR}"/LOG/processing_R_log_$CURRENT_DAY.log
echo -e "\n" >> "${OUT_DIR}"/LOG/processing_shell_log_$CURRENT_DAY.log
node_check=`echo "${r_var[@]}" | sed -n "1p"` # this also serves as a variable check variable. See the R script.
rscript_display=`echo "${r_var[@]}"`
echo -e "Done!\n\n"
if [ "$node_check" == "none_existent" ]; then  # use "$group_summary" (quotations) to avid "too many arguments" error
	echo -e "${COLOUR_RED}\nERROR: -d or -r variables not found in the -n node annotation file. Program terminated.${NO_COLOUR}\n" >&2
	# end time and display
	end_t=`date +%s`
	tot=`hms $((end_t-start_t))`
	echo -e "\n"
	echo -e "Total run time: $tot"
	echo -e "\n"
	exit 1
fi
echo -e "$rscript_display"  # print the screen display from the R script
# Below: producing Rplots.pdf is a ggsave() problem (to be fixed by the ggplot2 dev): temporary workaround
if [ -f "${OUT_DIR}"/OUTPUT/Rplots.pdf ]; then
	rm "${OUT_DIR}"/OUTPUT/Rplots.pdf
fi
# -- set up variables for output ml data file
echo -e "\n"
# Univariate prior knowledge (flag -u; -k is a deprecated alias) is
# incorporated INSIDE each nested CV fold (RBioFS univariate.fs) on the raw
# _2D.csv; CVUNI is set by flag parsing (sys_init_*.sh). The old
# whole-dataset _w_prior.csv pre-filter used test-set labels to select
# features (leakage) and is no longer fed to the ML step.
dat_ml_file="${OUT_DIR}/OUTPUT/${MAT_FILENAME_WO_EXT}_2D.csv"
# -- file check before next step --
check_file "$dat_ml_file" "Working data file for ML analysis not found. Program terminated."
# if ! [ -f "$dat_ml_file" ]; then
# 	# >&2 means assign file descripter 2 (stderr). >&1 means assign to file descripter 1 (stdout)
# 	echo -e "${COLOUR_RED}\nERROR: Unsupervised analysis failed. Program terminated.${NO_COLOUR}\n" >&2
# 	exit 1  # exit 1: terminating with error
# fi
# -- additional display --
echo -e "Data for machine learning w prior knowledge incorporation: ${MAT_FILENAME_WO_EXT}_w_prior.csv"
# echo -e "Data for machine learning saved to file (wo univariate): ${MAT_FILENAME_WO_EXT}_2d_no_uni.csv"
echo -e "Data for machine learning wo prior knowledge incorporation: ${MAT_FILENAME_WO_EXT}_2D.csv"
echo -e "=========================================================================="


# ------ SVM machine learning analysis ------
echo -e "\n"
echo -e "CV-rRF-FS-SVR machine learning (regression)"
echo -e "=========================================================================="
echo -en "Univariate prior knowledge incorporation: "
if [ $CVUNI == TRUE ]; then
	echo -e "ON (in-fold, leakage-proof)"
else
	echo -e "OFF"
fi
echo -e "Processing data file: ${COLOUR_GREEN_L}${MAT_FILENAME_WO_EXT}_2D.csv${NO_COLOUR}"
echo -en "Univariate reduction for CV-SVM-rRF-FS: "
if [ $UFLAG -eq 1 ]; then
	echo -e "OFF"
else
	echo -e "ON"
fi
echo -en "Parallel computing: "
if [ $PSETTING == "FALSE" ]; then
	echo -e "OFF"
else
	echo -e "ON"
	echo -e "Cores: $CORES (Set value. Max thread number minus one if exceeds the hardware config)"
fi
if [ $XFLAG -eq 0 ]; then
	# echo -e "Cross-validation only: ON"
	if [ $LFLAG -eq 0 ]; then
		# echo -e "No feature selection: ON"
		ml_script="cv_reg_ml_svm_nofs.R"
	else
		# echo -e "No feature selection: OFF"
		ml_script="cv_reg_ml_svm.R"
	fi
else
	# echo -e "Cross-validation only: OFF"
	if [ $LFLAG -eq 0 ]; then
		# echo -e "No feature selection: ON"
		ml_script="reg_ml_svm_nofs.R"
	else
		# echo -e "No feature selection: OFF"
		ml_script="reg_ml_svm.R"
	fi
fi
echo -en "CV-rRF-FS-SVR machine learning analysis..."
echo -e "--------------------- source script: $ml_script ---------------------\n" >>"${OUT_DIR}"/LOG/processing_R_log_$CURRENT_DAY.log
r_var=`Rscript ./R_files/$ml_script "$dat_ml_file" "$MAT_FILENAME_WO_EXT" \
"${OUT_DIR}/OUTPUT" \
"$PSETTING" "$CORES" \
"$cpu_cluster" "$training_percentage" \
"$svm_cv_centre_scale" "$svm_cv_kernel" "$svm_cv_cross_k" "$svm_cv_tune_method" "$svm_cv_tune_cross_k" "$svm_cv_tune_boot_n" \
"$svm_cv_fs_rf_ifs_ntree" "$svm_cv_fs_rf_sfs_ntree" "$svm_cv_best_model_method" "$svm_cv_fs_count_cutoff" \
"$svm_cross_k" "$svm_tune_cross_k" "$svm_tune_boot_n" \
"$svm_perm_method" "$svm_perm_n" \
"$svm_perm_plot_symbol_size" "$svm_perm_plot_legend_size" "$svm_perm_plot_x_label_size" "$svm_perm_plot_x_tick_label_size" \
"$svm_perm_plot_y_label_size" "$svm_perm_plot_y_tick_label_size" "$svm_perm_plot_width" "$svm_perm_plot_height" \
"$svm_roc_threshold" "$svm_roc_smooth" "$svm_roc_symbol_size" "$svm_roc_legend_size" "$svm_roc_x_label_size" \
"$svm_roc_x_tick_label_size" "$svm_roc_y_label_size" "$svm_roc_y_tick_label_size" "$svm_roc_width" "$svm_roc_height" \
"$rffs_htmap_textsize_col" "$rffs_htmap_textangle_col" \
"$htmap_lab_row" "$rffs_htmap_textsize_row" \
"$rffs_htmap_keysize" "$rffs_htmap_key_xlab" "$rffs_htmap_key_ylab" \
"$rffs_htmap_margin" "$rffs_htmap_width" "$rffs_htmap_height" \
"$CVUNI" "$log2_trans" "$uni_fdr" "$uni_alpha" \
"$random_state" \
--save 2>>"${OUT_DIR}"/LOG/processing_R_log_$CURRENT_DAY.log \
| tee -a "${OUT_DIR}"/LOG/processing_shell_log_$CURRENT_DAY.log`
echo -e "\n" >> "${OUT_DIR}"/LOG/processing_R_log_$CURRENT_DAY.log
echo -e "\n" >> "${OUT_DIR}"/LOG/processing_shell_log_$CURRENT_DAY.log
rscript_display=`echo "${r_var[@]}"`
# Below: producing Rplots.pdf is a ggsave() problem (to be fixed by the ggplot2 dev): temporary workaround
if [ -f "${OUT_DIR}"/OUTPUT/Rplots.pdf ]; then
	rm "${OUT_DIR}"/OUTPUT/Rplots.pdf
fi
# -- error handling --
if [ $LFLAG -eq 1 ]; then
	case "$rscript_display" in
		fs_failure)
			echo -e "${COLOUR_RED}\nERROR: CV-rRF-FS-SVR failed. Program terminated.${NO_COLOUR}\n\n" >&2
			end_t=`date +%s`
			tot=`hms $((end_t-start_t))`
			echo -e "\nTotal run time: $tot\n"
			exit 1
			;;
		*)
			# no error — proceed
			;;
	esac
fi
# -- set up variables for output svm model file
# svm_model_file="${OUT_DIR}/OUTPUT/${MAT_FILENAME_WO_EXT}_final_svm_model.Rdata"
if [ $XFLAG -eq 0 ]; then
	if [ $LFLAG -eq 0 ]; then
		svm_model_file="${OUT_DIR}/OUTPUT/cv_only_nofs_${MAT_FILENAME_WO_EXT}_final_svr_model.Rdata"
	else
		svm_model_file="${OUT_DIR}/OUTPUT/cv_only_${MAT_FILENAME_WO_EXT}_final_svr_model.Rdata"
	fi
else
	if [ $LFLAG -eq 0 ]; then
		svm_model_file="${OUT_DIR}/OUTPUT/nofs_${MAT_FILENAME_WO_EXT}_final_svr_model.Rdata"
	else
		svm_model_file="${OUT_DIR}/OUTPUT/${MAT_FILENAME_WO_EXT}_final_svr_model.Rdata"
	fi
fi
echo -e "Done!"
# -- file check and merge config file with svm model file --
check_file "$svm_model_file" "Final SVR model file not found. Program terminated."
merge_rdata	"$dat_process_config_file" "$svm_model_file"
echo -e "SVM analysis results saved to file: ${MAT_FILENAME_WO_EXT}_svm_results.txt\n\n"
echo -e "$rscript_display" # print the screen display from the R script
echo -e "=========================================================================="


# ------ PLSR validation of SVM analysis ------
echo -e "\n"
echo -e "PLSR machine learning for SVM results evaluation"
echo -e "=========================================================================="
echo -e "SVM model file: ${COLOUR_GREEN_L}${MAT_FILENAME_WO_EXT}_final_svm_model.Rdata${NO_COLOUR}"
echo -en "Parallel computing: "
if [ $PSETTING == "FALSE" ]; then
	echo -e "OFF"
else
	echo -e "ON"
	echo -e "Cores: $CORES"
fi
if [ $XFLAG -eq 0 ]; then
	pls_script=cv_reg_plsr_val_svm.R
else
	pls_script=reg_plsr_val_svm.R
fi
echo -en "PLSR analysis..."
echo -e "--------------------- source script: $pls_script ---------------------\n" >>"${OUT_DIR}"/LOG/processing_R_log_$CURRENT_DAY.log
r_var=`Rscript ./R_files/$pls_script "$svm_model_file" "$MAT_FILENAME_WO_EXT" \
"${OUT_DIR}/OUTPUT" \
"$PSETTING" "$CORES" \
"$cpu_cluster" \
"$plsda_validation" "$plsda_validation_segment" "$plsda_init_ncomp" "$plsda_ncomp_select_method" \
"$plsda_ncomp_select_plot_symbol_size" "$plsda_ncomp_select_plot_legend_size" \
"$plsda_ncomp_select_plot_x_label_size" "$plsda_ncomp_select_plot_x_tick_label_size" \
"$plsda_ncomp_select_plot_y_label_size" "$plsda_ncomp_select_plot_y_tick_label_size" \
"$plsda_perm_method" "$plsda_perm_n" \
"$plsda_perm_plot_symbol_size" "$plsda_perm_plot_legend_size" \
"$plsda_perm_plot_x_label_size" "$plsda_perm_plot_x_tick_label_size" \
"$plsda_perm_plot_y_label_size" "$plsda_perm_plot_y_tick_label_size" \
"$plsda_perm_plot_width" "$plsda_perm_plot_height" \
"$plsda_scoreplot_ellipse_conf" \
"$pca_biplot_symbol_size" \
"$pca_biplot_ellipse" \
"$pca_biplot_multi_density" "$pca_biplot_multi_striplabel_size" \
"$pca_rightside_y" "$pca_x_tick_label_size" "$pca_y_tick_label_size" \
"$pca_width" "$pca_height" \
"$plsda_roc_smooth" \
"$svm_roc_symbol_size" "$svm_roc_legend_size" "$svm_roc_x_label_size" "$svm_roc_x_tick_label_size" \
"$svm_roc_y_label_size" "$svm_roc_y_tick_label_size" \
"$plsda_vip_alpha" "$plsda_vip_boot" "$plsda_vip_boot_n" \
"$plsda_vip_plot_errorbar" "$plsda_vip_plot_errorbar_width" "$plsda_vip_plot_errorbar_label_size" \
"$plsda_vip_plot_x_textangle" "$plsda_vip_plot_x_label_size" "$plsda_vip_plot_x_tick_label_size" \
"$plsda_vip_plot_y_label_size" "$plsda_vip_plot_y_tick_label_size" \
"$plsda_vip_plot_width" "$plsda_vip_plot_height" \
"$random_state" \
--save 2>>"${OUT_DIR}"/LOG/processing_R_log_$CURRENT_DAY.log \
| tee -a "${OUT_DIR}"/LOG/processing_shell_log_$CURRENT_DAY.log`
echo -e "\n" >> "${OUT_DIR}"/LOG/processing_R_log_$CURRENT_DAY.log
echo -e "\n" >> "${OUT_DIR}"/LOG/processing_shell_log_$CURRENT_DAY.log
rscript_display=`echo "${r_var[@]}"`
# Below: producing Rplots.pdf is a ggsave() problem (to be fixed by the ggplot2 dev): temporary workaround
if [ -f "${OUT_DIR}"/OUTPUT/Rplots.pdf ]; then
	rm "${OUT_DIR}"/OUTPUT/Rplots.pdf
fi
# -- set up variables for output pls-da model file
if [ $XFLAG -eq 0 ]; then
	pls_model_file="${OUT_DIR}/OUTPUT/cv_only_${MAT_FILENAME_WO_EXT}_final_plsr_model.Rdata"
else
	pls_model_file="${OUT_DIR}/OUTPUT/${MAT_FILENAME_WO_EXT}_final_plsr_model.Rdata"
fi
echo -e "Done!"
# -- file check before next step --
check_file "$pls_model_file" "Final PLSR model file not found. Program terminated."

echo -e "Additional PLSR analysis results saved to file: ${MAT_FILENAME_WO_EXT}_plsr_results.txt\n\n"
echo -e "$rscript_display" # print the screen display from the R script
echo -e "=========================================================================="


# end time and display
end_t=`date +%s`
tot=`hms $((end_t-start_t))`
echo -e "\n"
echo -e "Total run time: $tot"
echo -e "\n"
