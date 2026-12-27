# LLM-aided classification of ASD versus GDD/LD

Reference implementation for “Interpretable behavioral phenotyping for early differential diagnosis of autism spectrum disorder using LLM-aided feature engineering: a multicenter study in China”. No patient records, trained weights or study estimates are distributed. For research illustration only.

## Start here

Extract all six files into one directory and open a terminal there. Run one mode at a time.

~~~sh
Rscript --vanilla model.R demo
~~~

Only base R is needed. The bundled example.csv has 480 fictional records. Expect 288 training, 82 internal and 110 external rows. Inspect results-demo/partition.csv, cv.csv, metrics.csv, calibration and decision curve tables and PDFs. A fold number of zero denotes a held-out record. Each run replaces outputs for its mode. Use a fresh working directory per dataset.

For the caret modes, install compatible packages in R:

~~~r
install.packages(c("caret","pROC","randomForest","kernlab","nnet","xgboost"))
~~~

The quick example was tested with R 3.6.2, caret 6.0-86 and xgboost 1.4.1.1 on Windows. Use compatible package versions (archived binaries may be needed for older R). See session.txt in the output for your environment.

~~~sh
Rscript --vanilla model.R quick
Rscript --vanilla model.R full
~~~

* quick compares all five classifiers using the settings reported in Supplementary Table 1, without repeating the search. Optional four mode omits XGBoost for dependency checks.
* full uses binomial logistic regression, 24 RF combinations, 28 radial SVM combinations, 30 single-hidden-layer MLP combinations and 1,000 random XGBoost configurations within the reported bounds. Draws are uniform, with discrete rounds, depth and minimum child weight. The explicit random grid is passed to caret. Allow substantial compute time for over 10,000 fits. Neither the historical draws nor the original patient data are available here.
* All modes use stratified 10-fold training CV. Mean fold ROC AUC selects settings and classifier. Training CV scores are used for selection and may be optimistic. Only the selected training fit is evaluated on both holdouts. Synthetic rankings can differ from the paper. If XGBoost wins, training-set TreeSHAP contributions on the log-odds scale are ranked by mean absolute value and plotted (blue/grey/red = 0/1/2).
* Example conventions include a 0.5 classification cutoff, ten equal-width calibration bins and net benefit at thresholds 0.01 through 0.99. Undefined predictive values are NA. The examples do not replicate clinical results.

## Inputs and extraction

Python 3.10+ with standard library only. Run python extract.py to regenerate example.csv and a local mock output log. This tests template insertion and parsing using simulated replies with placeholder evidence. No LLM is required for this path.

For local inference, serve the study checkpoint (Qwen3-32B-2504 as described in Methods) with vLLM on loopback port 8000. Set MODEL_ID to its verified served name and LOCAL_TOKEN if required. Use only approved, de-identified inputs. The script uses temperature 0.7 and top_p 0.8. ASD.txt and GDD.txt contain the two Round 5 Chinese templates from the supplement. The record is inserted at the blank ASD slot or replaces the GDD placeholder.

~~~sh
python extract.py --live records.csv
Rscript --vanilla model.R full private.csv
~~~

Use UTF-8 CSV with id,city,date,diagnosis,age_months,sex,complaint,history,observation. Only the last five fields enter prompts. Supply one eligible encounter per unique patient after deduplication. Check evidence and all labels locally before analysis. An invalid reply stops processing. Discard partial tables after errors. Keep all input, JSONL evidence logs and results private.

The modeling CSV follows example.csv exactly. Use ISO dates and English city names as in model.R. Chongqing through May 2024 is training, June–December 2024 is internal validation. The other eleven cities are external only. All dates must fall in 2022–2024. ASD is positive, GDD and LD are pooled. Only A1–A3, B1–B4 and C1–C5 are predictors. Absent, uncertain and present map to 0, 1 and 2. GLM and RF use factors, the other models use numeric codes. The developmental prompt requests six outputs. Gross motor, fine motor, language, cognition and adaptive functioning (sixth output) enter the model. The separate social output remains in the log only.
