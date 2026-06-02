create or replace FUNCTION REP_FNC_PREPAID_SUMMARY_BAL (
    P_BANK_CODE  IN USER_OPERATIONS.BANK_CODE%TYPE,
    P_FROM_DATE  IN DATE,
    P_TO_DATE    IN DATE,
    P_PROGRAM_CODE IN PROGRAM.PROGRAM_CODE%TYPE
) RETURN REP_TABTYP_PREP_SUMM_BAL
    PIPELINED
IS
/*
************************************************************************
  *    Ver#    Author         Date           Description
  *    0.1     Abhishek N     29-Jan-2026    Initial Version Used for Prepaid Summary Balance Report
************************************************************************
*/
/*WITH REFERENCE : REP_FNC_TRANSACTION_DETAIL AND REP_FNC_INCOMING_SUMMARY AND ELT_IPM_FIRST_PRES_PKG*/
    PRAGMA AUTONOMOUS_TRANSACTION;
    LV_PROGRAM_NAME         VARCHAR2(100) := 'REP_FNC_PREPAID_SUMMARY_BAL';    
    OUT_REC                 REP_OBJTYP_PREP_SUMM_BAL := NEW REP_OBJTYP_PREP_SUMM_BAL();
    V_CURRENCY_CODE         CURRENCY_TABLE.CURRENCY_CODE%TYPE;
    --V_CURRENCY_CODE_ALPHA   CURRENCY_TABLE.CURRENCY_CODE_ALPHA%TYPE;
    V_INTERCHANGE_FEE_CR_CNT   NUMBER:=0;
    V_INTERCHANGE_FEE_CR_AMT   TRANSACTION_HIST.TRANSACTION_AMOUNT%TYPE:=0;
    V_INTERCHANGE_FEE_DR_CNT   NUMBER:=0;
    V_INTERCHANGE_FEE_DR_AMT   TRANSACTION_HIST.TRANSACTION_AMOUNT%TYPE:=0;
    V_SETTLEMENT_DR_CNT   NUMBER:=0;
    V_SETTLEMENT_DR_AMT   TRANSACTION_HIST.TRANSACTION_AMOUNT%TYPE:=0;
    V_MARKUP_CNT             NUMBER := 0;
    V_MARKUP_AMT             TRANSACTION_HIST.TRANSACTION_AMOUNT%TYPE := 0;
    V_CASH_ADVANCE_CNT       NUMBER := 0;
    V_CASH_ADVANCE_AMT       TRANSACTION_HIST.TRANSACTION_AMOUNT%TYPE := 0;
    V_BAL_INQ_CNT            NUMBER:=0;
    V_BAL_INQ_AMT            TRANSACTION_HIST.TRANSACTION_AMOUNT%TYPE:=0;
    V_SEQ                    NUMBER := 0;
    Vc_Rate                  CONVERSION_RATE.MID_RATE%TYPE;
    Vd_Rate_Date             CONVERSION_RATE.RATE_DATE%TYPE;
    V_CONV_MARKUP_AMT        NUMBER:=0;
    V_CONV_CASH_ADV_AMT      NUMBER:=0;
    V_CONV_BAL_INQ_AMT       NUMBER:=0;  
    --MSJ STARTS
    LV_SETTLEMENT_CURR      TRANSACTION_HIST.TRANSACTION_CURRENCY%TYPE := '840'; 
    V_CONV_SETTLE_AMT_DR    NUMBER:=0; 
    V_CONV_INTERCHANGE_FEES_CR  NUMBER:=0; 
    V_CONV_INTERCHANGE_FEES_DR NUMBER:=0;
    --MSJ END
BEGIN
    OUT_REC.BANK_CODE := P_BANK_CODE;

    BEGIN
       SELECT bank_currency_code
       into V_CURRENCY_CODE
       FROM institution
       WHERE bank_code = P_BANK_CODE;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20001, 'No currency found for bank_code: ' || P_BANK_CODE);
        WHEN TOO_MANY_ROWS THEN
            RAISE_APPLICATION_ERROR(-20002, 'Multiple currencies found for bank_code: ' || P_BANK_CODE);
    END;

    BEGIN
    FOR A IN ( --MSJ
    SELECT IPI_CUR_CODE_RECON_CD,
           SUM(CASE WHEN FUNCTION_CODE = 783 THEN GRP_COUNT ELSE 0 END) AS SETTLEMENT_AMOUNT_DR_CNT,
           NVL(SUM(CASE WHEN FUNCTION_CODE = 783 THEN GRP_SETTLEMENT_AMOUNT_DR ELSE 0 END), 0) AS SETTLEMENT_AMOUNT_DR,
           SUM(CASE WHEN GRP_INTERCHANGE_FEES_CR > 0 THEN GRP_COUNT ELSE 0 END) AS INTERCHANGE_FEES_CR_CNT,
           NVL(SUM(GRP_INTERCHANGE_FEES_CR), 0) AS INTERCHANGE_FEES_CR,
           SUM(CASE WHEN GRP_INTERCHANGE_FEES_DR > 0 THEN GRP_COUNT ELSE 0 END) AS INTERCHANGE_FEES_DR_CNT,
           NVL(SUM(GRP_INTERCHANGE_FEES_DR), 0) AS INTERCHANGE_FEES_DR
    FROM (
        SELECT IPI_CUR_CODE_RECON_CD,
               FUNCTION_CODE,
               TRANSACTION_TYPE,
               IPI_JOB_ID,
               COUNT(*) AS GRP_COUNT,
               NVL(SUM(NVL(DECODE(TRANSACTION_TYPE, '19', NVL(SETTLEMENT_AMOUNT, 0),
                   '10', DECODE(REVERSAL_FLAG, 'R', NVL(SETTLEMENT_AMOUNT, 0), 0),
                   DECODE(REVERSAL_FLAG, 'R', 0, NVL(SETTLEMENT_AMOUNT, 0))), 0)), 0) AS GRP_SETTLEMENT_AMOUNT_DR,
               NVL(SUM(NVL(CASE
                   WHEN SIGN(INTERCHANGE_FEES) = 1 AND NVL(REVERSAL_FLAG, 'X') = 'O' THEN ABS(INTERCHANGE_FEES)
                   WHEN SIGN(INTERCHANGE_FEES) = -1 AND NVL(REVERSAL_FLAG, 'X') = 'R' THEN ABS(INTERCHANGE_FEES)
               END, 0)), 0) AS GRP_INTERCHANGE_FEES_CR,
               NVL(SUM(NVL(CASE
                   WHEN SIGN(INTERCHANGE_FEES) = 1 AND NVL(REVERSAL_FLAG, 'X') = 'R' THEN ABS(INTERCHANGE_FEES)
                   WHEN SIGN(INTERCHANGE_FEES) = -1 AND NVL(REVERSAL_FLAG, 'X') = 'O' THEN ABS(INTERCHANGE_FEES)
               END, 0)), 0) AS GRP_INTERCHANGE_FEES_DR
        FROM (
            SELECT IT.IPI_CUR_CODE_RECON_CD AS IPI_CUR_CODE_RECON_CD,
                   IT.IPI_JOB_ID,
                   IT.IPI_FUNCTION_CODE_NUM AS FUNCTION_CODE,
                   (NVL(IT.IPI_SETTLE_AMT, 0) / POWER(10, NVL(
                       (SELECT CURRENCY_EXPONENT FROM CURRENCY_TABLE
                        WHERE CURRENCY_CODE = IT.IPI_CUR_CODE_RECON_CD), 0))) AS SETTLEMENT_AMOUNT,
                   NVL((SELECT TRANSACTION_CODE FROM TRANSACTION_DEFINITION TD
                        WHERE ISO_PROCESSING_CODE = SUBSTR(IT.IPI_PROCESSING_CD, 1, 2)
                        AND ROWNUM = 1), SUBSTR(IT.IPI_PROCESSING_CD, 1, 2)) AS TRANSACTION_TYPE,
                   DECODE(IT.IPI_ADDITIONAL_DATA4_DESC, 'R', 'R', 'O') AS REVERSAL_FLAG,
                   NVL(TO_NUMBER(NVL(IT.IPI_ADDITIONAL_DATA3_DESC, '0')), 0) AS INTERCHANGE_FEES
            FROM IPM_INCOMING_T IT
            JOIN DEVICE D ON IT.BANK_CODE = D.BANK_CODE AND TRIM(IT.IPI_PAN_CD) = D.DEVICE_NUMBER
            WHERE IT.BANK_CODE = P_BANK_CODE
              AND TRUNC(IT.DATE_CREATE) BETWEEN TRUNC(P_FROM_DATE) AND TRUNC(P_TO_DATE)
              AND D.PRODUCT_TYPE = 'P'
              AND D.PROGRAM_CODE = NVL(P_PROGRAM_CODE, D.PROGRAM_CODE)
              AND IT.IPI_CUR_CODE_RECON_CD IS NOT NULL
              AND EXISTS (SELECT 1 FROM BATCHLOG
                          WHERE JOB_ID = IT.IPI_JOB_ID
                            AND BATCH_ID = 'IPM_INCOMING'
                            AND BANK_CODE = P_BANK_CODE
                            AND JOB_STATUS_CD = 2)
        )
        GROUP BY IPI_CUR_CODE_RECON_CD, FUNCTION_CODE, TRANSACTION_TYPE, IPI_JOB_ID
    )
    GROUP BY IPI_CUR_CODE_RECON_CD)
    --MSJ STARTS
    LOOP
DBMS_OUTPUT.PUT_LINE($$PLSQL_LINE||' <<<<<<<<<<<<LOOP STARTS');
           V_CONV_SETTLE_AMT_DR:= Elt_Conv_Amount.Conv_Amount(
                Amount               => A.SETTLEMENT_AMOUNT_DR,
                Origine_Currency     => A.IPI_CUR_CODE_RECON_CD,
                Destination_Currency => LV_SETTLEMENT_CURR, --MSJ
                Local_Currency       => V_CURRENCY_CODE,
                Conversion_Date      => INSTITUTION_DATE(P_BANK_CODE),
                Rate                 => Vc_Rate,
                Rate_Date            => Vd_Rate_Date,
                V_Bank               => P_BANK_CODE,
                Channel_Id           => DECLARATION_CST.CHANNEL_CIS
            );
            if V_CONV_SETTLE_AMT_DR = -1 then 
                TRACE.INSERT_MESSAGE(P_BANK_CODE, TRACE.G_ERROR, NULL, DECLARATION_CST.G_REPORT_CODE, LV_PROGRAM_NAME,
                ' P_BANK_CODE : ' || P_BANK_CODE || ' Origine_Currency : '   || A.IPI_CUR_CODE_RECON_CD
                  || ' Destination_Currency : ' || LV_SETTLEMENT_CURR);
                  V_SETTLEMENT_DR_AMT := V_SETTLEMENT_DR_AMT + 0;
            else                 
                V_SETTLEMENT_DR_AMT := V_SETTLEMENT_DR_AMT + NVL(V_CONV_SETTLE_AMT_DR, 0);
            end if;
            V_SETTLEMENT_DR_CNT := V_SETTLEMENT_DR_CNT + NVL(A.SETTLEMENT_AMOUNT_DR_CNT, 0);
DBMS_OUTPUT.PUT_LINE($$PLSQL_LINE||' INSIDE LOOP A.INTERCHANGE_FEES_CR='||A.INTERCHANGE_FEES_CR);
DBMS_OUTPUT.PUT_LINE($$PLSQL_LINE||' INSIDE LOOP A.IPI_CUR_CODE_RECON_CD='||A.IPI_CUR_CODE_RECON_CD);
            V_CONV_INTERCHANGE_FEES_CR:= Elt_Conv_Amount.Conv_Amount(
                Amount               => A.INTERCHANGE_FEES_CR,
                Origine_Currency     => A.IPI_CUR_CODE_RECON_CD,
                Destination_Currency => LV_SETTLEMENT_CURR, --MSJ
                Local_Currency       => V_CURRENCY_CODE,
                Conversion_Date      => INSTITUTION_DATE(P_BANK_CODE),
                Rate                 => Vc_Rate,
                Rate_Date            => Vd_Rate_Date,
                V_Bank               => P_BANK_CODE,
                Channel_Id           => DECLARATION_CST.CHANNEL_CIS
            );
DBMS_OUTPUT.PUT_LINE($$PLSQL_LINE||' INSIDE LOOP V_CONV_INTERCHANGE_FEES_CR='||V_CONV_INTERCHANGE_FEES_CR);
            if V_CONV_INTERCHANGE_FEES_CR = -1 then 
                TRACE.INSERT_MESSAGE(P_BANK_CODE, TRACE.G_ERROR, NULL, DECLARATION_CST.G_REPORT_CODE, LV_PROGRAM_NAME,
                ' P_BANK_CODE : ' || P_BANK_CODE || ' Origine_Currency : '   || A.IPI_CUR_CODE_RECON_CD
                  || ' Destination_Currency : ' || LV_SETTLEMENT_CURR);
                  V_INTERCHANGE_FEE_CR_AMT := V_INTERCHANGE_FEE_CR_AMT + 0;
DBMS_OUTPUT.PUT_LINE($$PLSQL_LINE||' INSIDE LOOP V_INTERCHANGE_FEE_CR_AMT='||V_INTERCHANGE_FEE_CR_AMT);
            else 
DBMS_OUTPUT.PUT_LINE($$PLSQL_LINE||' INSIDE LOOP V_CONV_INTERCHANGE_FEES_CR='||V_CONV_INTERCHANGE_FEES_CR);
                 V_INTERCHANGE_FEE_CR_AMT := V_INTERCHANGE_FEE_CR_AMT + NVL(V_CONV_INTERCHANGE_FEES_CR, 0);
DBMS_OUTPUT.PUT_LINE($$PLSQL_LINE||' INSIDE LOOP V_INTERCHANGE_FEE_CR_AMT='||V_INTERCHANGE_FEE_CR_AMT);
            end if;
             V_INTERCHANGE_FEE_CR_CNT := V_INTERCHANGE_FEE_CR_CNT + NVL(A.INTERCHANGE_FEES_CR_CNT, 0);
DBMS_OUTPUT.PUT_LINE($$PLSQL_LINE||' >>>>INSIDE LOOP A.INTERCHANGE_FEES_DR='||A.INTERCHANGE_FEES_DR);
DBMS_OUTPUT.PUT_LINE($$PLSQL_LINE||' >>>>INSIDE LOOP A.IPI_CUR_CODE_RECON_CD='||A.IPI_CUR_CODE_RECON_CD);
            V_CONV_INTERCHANGE_FEES_DR:= Elt_Conv_Amount.Conv_Amount(
                Amount               => A.INTERCHANGE_FEES_DR,
                Origine_Currency     => A.IPI_CUR_CODE_RECON_CD,
                Destination_Currency => LV_SETTLEMENT_CURR, --MSJ
                Local_Currency       => V_CURRENCY_CODE,
                Conversion_Date      => INSTITUTION_DATE(P_BANK_CODE),
                Rate                 => Vc_Rate,
                Rate_Date            => Vd_Rate_Date,
                V_Bank               => P_BANK_CODE,
                Channel_Id           => DECLARATION_CST.CHANNEL_CIS
            );
DBMS_OUTPUT.PUT_LINE($$PLSQL_LINE||' INSIDE LOOP V_CONV_INTERCHANGE_FEES_DR='||V_CONV_INTERCHANGE_FEES_DR);
            if V_CONV_INTERCHANGE_FEES_DR = -1 then 
                TRACE.INSERT_MESSAGE(P_BANK_CODE, TRACE.G_ERROR, NULL, DECLARATION_CST.G_REPORT_CODE, LV_PROGRAM_NAME,
                ' P_BANK_CODE : ' || P_BANK_CODE || ' Origine_Currency : '   || A.IPI_CUR_CODE_RECON_CD
                  || ' Destination_Currency : ' || LV_SETTLEMENT_CURR);
                  V_INTERCHANGE_FEE_DR_AMT := V_INTERCHANGE_FEE_DR_AMT + 0;
DBMS_OUTPUT.PUT_LINE($$PLSQL_LINE||' INSIDE LOOP V_INTERCHANGE_FEE_DR_AMT='||V_INTERCHANGE_FEE_DR_AMT);
            else 
DBMS_OUTPUT.PUT_LINE($$PLSQL_LINE||' INSIDE LOOP V_CONV_INTERCHANGE_FEES_DR='||V_CONV_INTERCHANGE_FEES_DR);
                 V_INTERCHANGE_FEE_DR_AMT := V_INTERCHANGE_FEE_DR_AMT + NVL(V_CONV_INTERCHANGE_FEES_DR, 0);
DBMS_OUTPUT.PUT_LINE($$PLSQL_LINE||' INSIDE LOOP V_INTERCHANGE_FEE_DR_AMT='||V_INTERCHANGE_FEE_DR_AMT);
            end if;
            V_INTERCHANGE_FEE_DR_CNT := V_INTERCHANGE_FEE_DR_CNT + NVL(A.INTERCHANGE_FEES_DR_CNT, 0);
DBMS_OUTPUT.PUT_LINE($$PLSQL_LINE||' LOOP ENDS>>>>>>>>>>>>>>>>>>>>>');
DBMS_OUTPUT.PUT_LINE('');
    END LOOP;
    --MSJ END
    EXCEPTION
    WHEN OTHERS THEN
DBMS_OUTPUT.PUT_LINE($$PLSQL_LINE||' EXCEPTION');
         V_CURRENCY_CODE := LV_SETTLEMENT_CURR;--NEW --MSJ
         V_SETTLEMENT_DR_CNT := 0;
         V_SETTLEMENT_DR_AMT := 0;
         V_INTERCHANGE_FEE_CR_CNT := 0;
         V_INTERCHANGE_FEE_CR_AMT := 0;
         V_INTERCHANGE_FEE_DR_CNT := 0;
         V_INTERCHANGE_FEE_DR_AMT := 0;
    END;
DBMS_OUTPUT.PUT_LINE($$PLSQL_LINE||' OUTSIDE V_INTERCHANGE_FEE_CR_AMT='||V_INTERCHANGE_FEE_CR_AMT);
    BEGIN--NEW
     SELECT currency_code_alpha
    INTO OUT_REC.CURRENCY
    FROM currency_table
    WHERE currency_code =V_CURRENCY_CODE;
    EXCEPTION
    WHEN OTHERS THEN
    OUT_REC.CURRENCY:='USD';
    END;
/*IF processing code is 31, then it is Balance Inquiry*/
    BEGIN
    FOR J in
       (SELECT BILLING_CURRENCY,
            count(1) AS BALANCE_INQUIRY_cnt,
            nvl(sum(NVL(TRANSACTION_FEE,0)),0) as BALANCE_INQUIRY_AMT
      /* INTO V_BAL_INQ_CNT,
            V_BAL_INQ_AMT*/
       FROM Transactions T1
       WHERE NETWORK_CODE = '02'
              AND PRODUCT_TYPE = 'P'
              AND Code_Action = '000'
              and substr(processing_code,1,2) = '31'
              AND trunc(Transaction_Local_Date) BETWEEN TRUNC(P_FROM_DATE) AND TRUNC(P_TO_DATE)
              AND Issuing_Bank = P_BANK_CODE
              and program_code = NVL(p_program_code,program_code)
              group by BILLING_CURRENCY)
    LOOP
         V_CONV_BAL_INQ_AMT:= Elt_Conv_Amount.Conv_Amount(
                Amount               => J.BALANCE_INQUIRY_AMT,
                Origine_Currency     => J.BILLING_CURRENCY,
                Destination_Currency => LV_SETTLEMENT_CURR, --MSJ
                Local_Currency       => V_CURRENCY_CODE,
                Conversion_Date      => INSTITUTION_DATE(P_BANK_CODE),
                Rate                 => Vc_Rate,
                Rate_Date            => Vd_Rate_Date,
                V_Bank               => P_BANK_CODE,
                Channel_Id           => DECLARATION_CST.CHANNEL_CIS
            );
            /*V_BAL_INQ_CNT := V_BAL_INQ_CNT + NVL(J.BALANCE_INQUIRY_CNT, 0);
            V_BAL_INQ_AMT := V_BAL_INQ_AMT + NVL(V_CONV_BAL_INQ_AMT, 0);*/ --- commented by Ramesh 
 ----added by Ramesh Start        
IF V_CONV_BAL_INQ_AMT = -1 THEN
    TRACE.INSERT_MESSAGE(
        P_BANK_CODE, TRACE.G_ERROR, NULL,
        DECLARATION_CST.G_REPORT_CODE, LV_PROGRAM_NAME,
        ' P_BANK_CODE : ' || P_BANK_CODE ||
        ' Origine_Currency : ' || J.BILLING_CURRENCY ||
        ' Destination_Currency : ' || LV_SETTLEMENT_CURR
    );
    V_BAL_INQ_AMT := V_BAL_INQ_AMT + 0;
ELSE
    V_BAL_INQ_AMT := V_BAL_INQ_AMT + NVL(V_CONV_BAL_INQ_AMT, 0);
END IF;
V_BAL_INQ_CNT := V_BAL_INQ_CNT + NVL(J.BALANCE_INQUIRY_CNT, 0);
 ----added by Ramesh End                   
    END LOOP;
    EXCEPTION
    WHEN OTHERS THEN
        V_BAL_INQ_CNT := 0;
        V_BAL_INQ_AMT := 0;
    END;

/*IF transaction_code is 03 and 04, then it is CASH_ADVANCE. Not considering the amount which got refunded/reversed*/

    BEGIN
    FOR I IN 
       (SELECT A.BILLING_CURRENCY AS BILLING_CURRENCY,
             sum(nvl(case when nvl(a.CONVERSION_FEES,0)>0 then 1 else 0 end,0)) AS MARKUP_FEES_CNT,
            SUM(NVL (A.CONVERSION_FEES, 0)) AS MARKUP_FEES_AMT,
            Sum(case when transaction_code in ('03','04') then 1 else 0 end) as CASH_ADVANCE_CNT,
            SUM(case when transaction_code in ('03','04') then
            (NVL (CASH_FEES, 0) + NVL (SERVICE_TAX, 0) + NVL ( SERVICE_TAX_MARKUP, 0) + NVL (CONVERSION_FEES, 0))  else 0 end) AS CASH_ADVANCE_AMT
      /* INTO V_MARKUP_CNT,
            V_MARKUP_AMT,
            V_CASH_ADVANCE_CNT,
            V_CASH_ADVANCE_AMT*/
       FROM TRANSACTION_HIST a
       WHERE a.NETWORK_CODE     = '02'
             AND a.PRODUCT_TYPE     = 'P'
             AND a.ISSUER_BANK_CODE = P_BANK_CODE
             AND TRUNC(a.PROCESSING_DATE) BETWEEN TRUNC(P_FROM_DATE) AND TRUNC(P_TO_DATE)
             AND nvl(a.REVERSAL_FLAG,'O')='O'
             and a.product_code= NVL(p_program_code,a.product_code)
             AND NOT EXISTS (SELECT 1 FROM TRANSACTION_HIST B
                             WHERE B.NETWORK_CODE     = A.NETWORK_CODE
                                   AND B.PRODUCT_TYPE     = A.PRODUCT_TYPE
                                   AND B.ISSUER_BANK_CODE = A.ISSUER_BANK_CODE
                                   AND B.MICROFILM_REF_NUMBER= A.MICROFILM_REF_NUMBER
                                   AND B.REVERSAL_FLAG='R')
            GROUP BY BILLING_CURRENCY)
            LOOP
 /* Convert markup amount to settlement currency (840) */
            V_CONV_MARKUP_AMT := Elt_Conv_Amount.Conv_Amount(
                Amount               => I.MARKUP_FEES_AMT,
                Origine_Currency     => I.BILLING_CURRENCY,
                Destination_Currency => LV_SETTLEMENT_CURR, --MSJ
                Local_Currency       => V_CURRENCY_CODE,
                Conversion_Date      => INSTITUTION_DATE(P_BANK_CODE),
                Rate                 => Vc_Rate,
                Rate_Date            => Vd_Rate_Date,
                V_Bank               => P_BANK_CODE,
                Channel_Id           => DECLARATION_CST.CHANNEL_CIS
            );

----  Added by Ramesh Start

IF V_CONV_MARKUP_AMT = -1 THEN
    TRACE.INSERT_MESSAGE(
        P_BANK_CODE, TRACE.G_ERROR, NULL,
        DECLARATION_CST.G_REPORT_CODE, LV_PROGRAM_NAME,
        ' P_BANK_CODE : ' || P_BANK_CODE ||
        ' Origine_Currency : ' || I.BILLING_CURRENCY ||
        ' Destination_Currency : ' || LV_SETTLEMENT_CURR
    );
    V_MARKUP_AMT := V_MARKUP_AMT + 0;
ELSE
    V_MARKUP_AMT := V_MARKUP_AMT + NVL(V_CONV_MARKUP_AMT, 0);
END IF;

V_MARKUP_CNT := V_MARKUP_CNT + NVL(I.MARKUP_FEES_CNT, 0);

            /* Convert cash advance amount to settlement currency (840) */
            V_CONV_CASH_ADV_AMT := Elt_Conv_Amount.Conv_Amount(
                Amount               => I.CASH_ADVANCE_AMT,
                Origine_Currency     => I.BILLING_CURRENCY,
                Destination_Currency => LV_SETTLEMENT_CURR, --MSJ
                Local_Currency       => V_CURRENCY_CODE,
                Conversion_Date      => INSTITUTION_DATE(P_BANK_CODE),
                Rate                 => Vc_Rate,
                Rate_Date            => Vd_Rate_Date,
                V_Bank               => P_BANK_CODE,
                Channel_Id           => DECLARATION_CST.CHANNEL_CIS
            );

IF V_CONV_CASH_ADV_AMT = -1 THEN
    TRACE.INSERT_MESSAGE(
        P_BANK_CODE, TRACE.G_ERROR, NULL,
        DECLARATION_CST.G_REPORT_CODE, LV_PROGRAM_NAME,
        ' P_BANK_CODE : ' || P_BANK_CODE ||
        ' Origine_Currency : ' || I.BILLING_CURRENCY ||
        ' Destination_Currency : ' || LV_SETTLEMENT_CURR
    );
    V_CASH_ADVANCE_AMT := V_CASH_ADVANCE_AMT + 0;
ELSE
    V_CASH_ADVANCE_AMT := V_CASH_ADVANCE_AMT + NVL(V_CONV_CASH_ADV_AMT, 0);
END IF;

V_CASH_ADVANCE_CNT := V_CASH_ADVANCE_CNT + NVL(I.CASH_ADVANCE_CNT, 0);

---- Added by Ramesh End

          /*  V_MARKUP_CNT       := V_MARKUP_CNT       + NVL(I.MARKUP_FEES_CNT, 0); --- Commented by Ramesh
            V_MARKUP_AMT       := V_MARKUP_AMT       + NVL(V_CONV_MARKUP_AMT, 0);
            V_CASH_ADVANCE_CNT := V_CASH_ADVANCE_CNT + NVL(I.CASH_ADVANCE_CNT, 0);
            V_CASH_ADVANCE_AMT := V_CASH_ADVANCE_AMT + NVL(V_CONV_CASH_ADV_AMT, 0);*/

             END LOOP;                      

    EXCEPTION
    WHEN OTHERS THEN
        V_MARKUP_CNT := 0;
        V_MARKUP_AMT := 0;
        V_CASH_ADVANCE_CNT := 0;
        V_CASH_ADVANCE_AMT := 0;
    END;
DBMS_OUTPUT.PUT_LINE($$PLSQL_LINE||' INSIDE LOOP V_INTERCHANGE_FEE_CR_AMT='||V_INTERCHANGE_FEE_CR_AMT);
                V_SEQ:=V_SEQ+1;
                OUT_REC.CATEGORY_NAME:='Commission Account Interchange';
                OUT_REC.CNT := nvl(V_INTERCHANGE_FEE_CR_CNT,0); 
                OUT_REC.AMT := NVL(V_INTERCHANGE_FEE_CR_AMT,0);
                OUT_REC.CATEGORY_SEQ:=V_SEQ;
                PIPE ROW (OUT_REC);

                V_SEQ:=V_SEQ+1;
                OUT_REC.CATEGORY_NAME:='Commission Account Cash Advance Interchange';
                OUT_REC.CNT := nvl(V_CASH_ADVANCE_CNT,0)+nvl(V_BAL_INQ_CNT,0); 
                OUT_REC.AMT := NVL(V_CASH_ADVANCE_AMT,0)+NVL(V_BAL_INQ_AMT,0);
                OUT_REC.CATEGORY_SEQ:=V_SEQ;
                PIPE ROW (OUT_REC);

                V_SEQ:=V_SEQ+1;
                OUT_REC.CATEGORY_NAME:='Commission Account Markup';
                OUT_REC.CNT := nvl(V_MARKUP_CNT,0); 
                OUT_REC.AMT := NVL(V_MARKUP_AMT,0);
                OUT_REC.CATEGORY_SEQ:=V_SEQ;
                PIPE ROW (OUT_REC);

                V_SEQ:=V_SEQ+1;
                OUT_REC.CATEGORY_NAME:='Charges account interchange';
                OUT_REC.CNT := nvl(V_INTERCHANGE_FEE_DR_CNT,0); 
                OUT_REC.AMT := NVL(V_INTERCHANGE_FEE_DR_AMT,0);
                OUT_REC.CATEGORY_SEQ:=V_SEQ;
                PIPE ROW (OUT_REC);

                V_SEQ:=V_SEQ+1;
                OUT_REC.CATEGORY_NAME:='Charges account Services and others';
                OUT_REC.CNT := nvl(V_SETTLEMENT_DR_CNT,0); 
                OUT_REC.AMT := NVL(V_SETTLEMENT_DR_AMT,0);
                OUT_REC.CATEGORY_SEQ:=V_SEQ;
                PIPE ROW (OUT_REC);

                V_SEQ:=V_SEQ+1;
                OUT_REC.CATEGORY_NAME:='Travel card collection (Wallet wise)';
                OUT_REC.CURRENCY:=NULL;
                OUT_REC.CNT := NULL; 
                OUT_REC.AMT := NULL;
                OUT_REC.CATEGORY_SEQ:=V_SEQ;
                PIPE ROW (OUT_REC);

/*------------------------------------------------------------------------------------------------------
-- 1) PAYABLE TO MASTERCARD    2) LOAD/BALANCE REFUND      3) INTRA WALLET TRANSACTIONS
  IF transaction_code is LC,LI and LA, then it is LOAD BALANCE. 
  IF transaction_code is 32, then it is REFUND BALANCE.
  IF transaction_code is 49 and 48, then it is INTRA_WALLET_TRANSACTION : Credit and debit Respectively.
  Not considering the Original amount which got refunded/reversed
------------------------------------------------------------------------------------------------------*/
            FOR I IN (SELECT    
                A.BILLING_CURRENCY AS currency,
                    SUM(CASE 
                            WHEN a.TRANSACTION_CODE NOT IN ('32','LC','IL','LA','48','49','U4','U5') THEN
                            (CASE WHEN A.NETWORK_CODE='02' THEN 1 ELSE 0 END)
                                    ELSE 0
                                    END
                                  ) AS Payable_to_MasterCard_CNT,
                SUM(CASE 
                    WHEN a.TRANSACTION_CODE NOT IN ('32','LC','IL','LA','48','49','U4','U5')  THEN 
                        (CASE WHEN A.NETWORK_CODE='02' THEN 
                         (CASE WHEN (a.TRANSACTION_CODE = '10')
                              THEN -1 * NVL(a.BILLING_AMOUNT, 0)
                            ELSE NVL(a.BILLING_AMOUNT, 0)
                            END
                          ) 
                          ELSE 0 END)

                      ELSE 0 END) AS Payable_to_MasterCard_AMT,
                SUM(CASE WHEN a.TRANSACTION_CODE IN ('32','LC','IL','LA','U1') THEN 1 ELSE 0 END) AS LOAD_BAL_REF_CNT,
                    /* Amount = sum(LC,LI,LA) - sum(32) */
                    ( NVL(SUM(CASE WHEN a.TRANSACTION_CODE IN ('LC','IL','LA','U1')
                                   THEN NVL(a.BILLING_AMOUNT,0) END), 0)
                      - NVL(SUM(CASE WHEN a.TRANSACTION_CODE = '32'
                                   THEN NVL(a.BILLING_AMOUNT,0) END), 0)
                    )                                      AS LOAD_BAL_REF_AMT,
                SUM(CASE WHEN a.TRANSACTION_CODE IN ('49','48','U4','U5') THEN 1 ELSE 0 END) AS INTRA_WAL_TRANS_CNT,
                    /* Amount = sum(49) - sum(48) */
                    ( NVL(SUM(CASE WHEN a.TRANSACTION_CODE IN ('49','U5')
                                   THEN NVL(a.BILLING_AMOUNT,0) END), 0)
                      - NVL(SUM(CASE WHEN a.TRANSACTION_CODE IN ('48','U4')
                                   THEN NVL(a.BILLING_AMOUNT,0) END), 0)
                    )                                      AS INTRA_WAL_TRANS_AMT
                FROM TRANSACTION_HIST a
                WHERE a.NETWORK_CODE IN ('02','00')
                  AND a.PRODUCT_TYPE = 'P'
                  AND a.ISSUER_BANK_CODE = P_BANK_CODE
                  AND nvl(a.REVERSAL_FLAG,'O')='O'
                  and a.product_code= NVL(p_program_code,a.product_code)
                  AND TRUNC(a.PROCESSING_DATE) BETWEEN TRUNC(P_FROM_DATE) AND TRUNC(P_TO_DATE)
                  AND NOT EXISTS (SELECT 1 FROM TRANSACTION_HIST B
                            WHERE B.NETWORK_CODE     = A.NETWORK_CODE
                            AND B.PRODUCT_TYPE     = A.PRODUCT_TYPE
                            AND B.ISSUER_BANK_CODE = A.ISSUER_BANK_CODE
                            AND B.MICROFILM_REF_NUMBER= A.MICROFILM_REF_NUMBER
                            AND B.REVERSAL_FLAG='R')
                GROUP BY A.BILLING_CURRENCY
            )
            LOOP

                Begin
                SELECT currency_code_alpha  
                INTO OUT_REC.CURRENCY
                FROM currency_table
                WHERE currency_code IN (I.currency);
                Exception
                when others then
                OUT_REC.CURRENCY:=null;
                end;

                 V_SEQ:=V_SEQ+1;
                 OUT_REC.CATEGORY_NAME:='Payable to MasterCard';
                 OUT_REC.CNT := nvl(I.Payable_to_MasterCard_CNT,0); 
                 OUT_REC.AMT := NVL(I.Payable_to_MasterCard_AMT,0);
                 OUT_REC.CATEGORY_SEQ:=V_SEQ;
                PIPE ROW (OUT_REC);

                V_SEQ:=V_SEQ+1;
                OUT_REC.CATEGORY_NAME:='Load/Balance Refund';
                 OUT_REC.CNT := nvl(I.LOAD_BAL_REF_CNT,0); 
                 OUT_REC.AMT := NVL(I.LOAD_BAL_REF_AMT,0);
                 OUT_REC.CATEGORY_SEQ:=V_SEQ;
                PIPE ROW (OUT_REC);

                V_SEQ:=V_SEQ+1;
                OUT_REC.CATEGORY_NAME:='Intra Wallet Transactions';
                 OUT_REC.CNT := nvl(I.INTRA_WAL_TRANS_CNT,0); 
                 OUT_REC.AMT := NVL(I.INTRA_WAL_TRANS_AMT,0);
                 OUT_REC.CATEGORY_SEQ:=V_SEQ;
                PIPE ROW (OUT_REC);
        END LOOP;

        IF V_SEQ=6 THEN
                 V_SEQ:=V_SEQ+1;
                 OUT_REC.CATEGORY_NAME:='Payable to MasterCard';
                 OUT_REC.CURRENCY:=NULL;
                 OUT_REC.CNT := NULL; 
                 OUT_REC.AMT := NULL;
                 OUT_REC.CATEGORY_SEQ:=V_SEQ;
                PIPE ROW (OUT_REC);

                V_SEQ:=V_SEQ+1;
                OUT_REC.CATEGORY_NAME:='Load/Balance Refund';
                OUT_REC.CURRENCY:=NULL;
                 OUT_REC.CNT := NULL; 
                 OUT_REC.AMT := NULL;
                 OUT_REC.CATEGORY_SEQ:=V_SEQ;
                PIPE ROW (OUT_REC);

                V_SEQ:=V_SEQ+1;
                OUT_REC.CATEGORY_NAME:='Intra Wallet Transactions';
                OUT_REC.CURRENCY:=NULL;
                 OUT_REC.CNT := NULL; 
                 OUT_REC.AMT := NULL;
                 OUT_REC.CATEGORY_SEQ:=V_SEQ;
                PIPE ROW (OUT_REC);
        END IF;
  RETURN;

EXCEPTION
  WHEN NO_DATA_FOUND THEN
    TRACE.INSERT_MESSAGE(
      P_BANK_CODE,
      TRACE.G_ERROR,
      NULL,
      DECLARATION_CST.G_REPORT_CODE,
      LV_PROGRAM_NAME,
      DBMS_UTILITY.FORMAT_ERROR_STACK
      || DBMS_UTILITY.FORMAT_ERROR_BACKTRACE
      || ' P_BANK_CODE : ' || P_BANK_CODE
      || ' FROM DATE : '   || TO_CHAR(P_FROM_DATE, 'YYYY-MM-DD HH24:MI:SS')
      || ' TO DATE : '     || TO_CHAR(P_TO_DATE,   'YYYY-MM-DD HH24:MI:SS')
    );
    COMMIT;  -- required for AUTONOMOUS_TRANSACTION
    RAISE;

  WHEN OTHERS THEN
    TRACE.INSERT_MESSAGE(
      P_BANK_CODE,
      TRACE.G_ERROR,
      NULL,
      DECLARATION_CST.G_REPORT_CODE,
      LV_PROGRAM_NAME,
      DBMS_UTILITY.FORMAT_ERROR_STACK
      || DBMS_UTILITY.FORMAT_ERROR_BACKTRACE
      || ' P_BANK_CODE : ' || P_BANK_CODE
      || ' FROM DATE : '   || TO_CHAR(P_FROM_DATE, 'YYYY-MM-DD HH24:MI:SS')
      || ' TO DATE : '     || TO_CHAR(P_TO_DATE,   'YYYY-MM-DD HH24:MI:SS')
    );
    COMMIT;  -- required for AUTONOMOUS_TRANSACTION
    RAISE;
END REP_FNC_PREPAID_SUMMARY_BAL;