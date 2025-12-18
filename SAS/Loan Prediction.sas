/**************************************************************************
Project: Loan Approval Prediction – Banking Analytics
Platform: SAS OnDemand for Academics
Author: Om Tilekar
**************************************************************************/

options nodate nonumber;

/**************************************************************************
1. LIBRARY SETUP
**************************************************************************/
libname bank "/home/u64318616/Projects/Shoe";

/**************************************************************************
2. IMPORT TRAINING & TEST DATA
**************************************************************************/
proc import datafile="/home/u64318616/Projects/Shoe/TRAINING_DS.csv"
    out=bank.training_ds
    dbms=csv
    replace;
    guessingrows=max;
run;

proc import datafile="/home/u64318616/Projects/Shoe/TESTING_DS.csv"
    out=bank.testing_ds
    dbms=csv
    replace;
    guessingrows=max;
run;

/**************************************************************************
3. BACKUP DATASETS
**************************************************************************/
data bank.training_bk;
    set bank.training_ds;
run;

data bank.testing_bk;
    set bank.testing_ds;
run;

/**************************************************************************
4. VARIABLE LABELING
**************************************************************************/
data bank.training_bk;
    set bank.training_bk;
    label
        SME_LOAN_ID_NO        = "Loan Application Number"
        GENDER               = "Gender"
        MARITAL_STATUS       = "Marital Status"
        FAMILY_MEMBERS       = "Family Members"
        QUALIFICATION        = "Qualification"
        EMPLOYMENT           = "Employment Type"
        CANDIDATE_INCOME     = "Applicant Income"
        GUARANTEE_INCOME     = "Co-Applicant Income"
        LOAN_AMOUNT          = "Loan Amount"
        LOAN_DURATION        = "Loan Duration"
        LOAN_HISTORY         = "Credit History"
        LOAN_LOCATION        = "Property Area"
        LOAN_APPROVAL_STATUS = "Loan Approval Status";
run;

/**************************************************************************
5. UNIVARIATE ANALYSIS – CATEGORICAL
**************************************************************************/
%macro uva_cat(ds, var);
proc freq data=&ds;
    tables &var;
run;

proc sgplot data=&ds;
    vbar &var;
run;
%mend;

%uva_cat(bank.training_bk, GENDER);
%uva_cat(bank.training_bk, MARITAL_STATUS);
%uva_cat(bank.training_bk, FAMILY_MEMBERS);
%uva_cat(bank.training_bk, QUALIFICATION);
%uva_cat(bank.training_bk, EMPLOYMENT);
%uva_cat(bank.training_bk, LOAN_HISTORY);
%uva_cat(bank.training_bk, LOAN_LOCATION);
%uva_cat(bank.training_bk, LOAN_APPROVAL_STATUS);

/**************************************************************************
6. UNIVARIATE ANALYSIS – NUMERICAL
**************************************************************************/
%macro uva_num(ds, var);
proc means data=&ds n nmiss min mean median max std;
    var &var;
run;

proc sgplot data=&ds;
    histogram &var;
run;
%mend;

%uva_num(bank.training_bk, CANDIDATE_INCOME);
%uva_num(bank.training_bk, GUARANTEE_INCOME);
%uva_num(bank.training_bk, LOAN_AMOUNT);
%uva_num(bank.training_bk, LOAN_DURATION);

/**************************************************************************
7. BIVARIATE ANALYSIS – CATEGORICAL VS TARGET
**************************************************************************/
%macro biva_cat(ds, v1, v2);
proc freq data=&ds;
    tables &v1*&v2 / plots=freqplot(twoway=stacked scale=grouppct);
run;
%mend;

%biva_cat(bank.training_bk, GENDER, LOAN_APPROVAL_STATUS);
%biva_cat(bank.training_bk, MARITAL_STATUS, LOAN_APPROVAL_STATUS);
%biva_cat(bank.training_bk, EMPLOYMENT, LOAN_APPROVAL_STATUS);
%biva_cat(bank.training_bk, LOAN_LOCATION, LOAN_APPROVAL_STATUS);

/**************************************************************************
8. IMPUTATION – CATEGORICAL VARIABLES (MODE) ✅ FIXED
**************************************************************************/
%macro impute_mode(ds, var);

    proc freq data=&ds noprint;
        tables &var / out=_freq_&var;
    run;

    proc sql noprint;
        select max(count) into :max_cnt
        from _freq_&var;
    quit;

    proc sql noprint;
        select &var into :mode_val
        from _freq_&var
        where count=&max_cnt;
    quit;

    data &ds;
        set &ds;
        if missing(&var) then &var="&mode_val";
    run;

%mend;

%impute_mode(bank.training_bk, GENDER);
%impute_mode(bank.training_bk, MARITAL_STATUS);
%impute_mode(bank.training_bk, FAMILY_MEMBERS);
%impute_mode(bank.training_bk, EMPLOYMENT);
%impute_mode(bank.training_bk, LOAN_HISTORY);
%impute_mode(bank.training_bk, LOAN_LOCATION);

/**************************************************************************
9. IMPUTATION – NUMERICAL VARIABLES (MEAN)
**************************************************************************/
proc stdize data=bank.training_bk
    method=mean
    reponly
    out=bank.training_imputed;
    var CANDIDATE_INCOME GUARANTEE_INCOME LOAN_AMOUNT LOAN_DURATION;
run;

proc stdize data=bank.testing_bk
    method=mean
    reponly
    out=bank.testing_imputed;
    var CANDIDATE_INCOME GUARANTEE_INCOME LOAN_AMOUNT LOAN_DURATION;
run;

/**************************************************************************
10. LOGISTIC REGRESSION MODEL
**************************************************************************/
proc logistic data=bank.training_imputed
    outmodel=bank.loan_model;
    
    class GENDER MARITAL_STATUS FAMILY_MEMBERS
          QUALIFICATION EMPLOYMENT LOAN_LOCATION / param=ref;

    model LOAN_APPROVAL_STATUS(event='Y') =
        GENDER
        MARITAL_STATUS
        FAMILY_MEMBERS
        QUALIFICATION
        EMPLOYMENT
        CANDIDATE_INCOME
        GUARANTEE_INCOME
        LOAN_AMOUNT
        LOAN_DURATION
        LOAN_HISTORY
        LOAN_LOCATION;

    output out=bank.train_predictions p=pred_prob;
run;

/**************************************************************************
11. SCORE TEST DATA
**************************************************************************/
proc logistic inmodel=bank.loan_model;
    score data=bank.testing_imputed
          out=bank.test_predictions;
run;

/**************************************************************************
12. ROC CURVE & AUC
**************************************************************************/
proc logistic data=bank.training_imputed plots(only)=roc;
    class GENDER MARITAL_STATUS FAMILY_MEMBERS
          QUALIFICATION EMPLOYMENT LOAN_LOCATION / param=ref;

    model LOAN_APPROVAL_STATUS(event='Y') =
        GENDER
        MARITAL_STATUS
        FAMILY_MEMBERS
        QUALIFICATION
        EMPLOYMENT
        CANDIDATE_INCOME
        GUARANTEE_INCOME
        LOAN_AMOUNT
        LOAN_DURATION
        LOAN_HISTORY
        LOAN_LOCATION;
run;

/**************************************************************************
13. KS STATISTIC
**************************************************************************/
proc npar1way data=bank.train_predictions edf;
    class LOAN_APPROVAL_STATUS;
    var pred_prob;
run;

/**************************************************************************
14. CONFUSION MATRIX (CUT-OFF = 0.5)
**************************************************************************/
data bank.train_classification;
    set bank.train_predictions;
    if pred_prob >= 0.5 then pred_class='Y';
    else pred_class='N';
run;

proc freq data=bank.train_classification;
    tables LOAN_APPROVAL_STATUS*pred_class / norow nocol nopercent;
    title "Confusion Matrix – Training Data";
run;

/**************************************************************************
15. TP / FP / TN / FN COUNTS
**************************************************************************/
proc sql;
    select
        sum(case when LOAN_APPROVAL_STATUS='Y' and pred_class='Y' then 1 else 0 end) as TP,
        sum(case when LOAN_APPROVAL_STATUS='N' and pred_class='Y' then 1 else 0 end) as FP,
        sum(case when LOAN_APPROVAL_STATUS='N' and pred_class='N' then 1 else 0 end) as TN,
        sum(case when LOAN_APPROVAL_STATUS='Y' and pred_class='N' then 1 else 0 end) as FN
    from bank.train_classification;
quit;

/**************************************************************************
16. VIEW SAMPLE OUTPUT
**************************************************************************/
proc print data=bank.train_predictions(obs=20);
    title "Training Data – Predicted Probabilities";
run;

proc print data=bank.test_predictions(obs=20);
    title "Testing Data – Predictions";
run;
