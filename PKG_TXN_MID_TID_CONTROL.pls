create or replace PACKAGE PKG_TXN_MID_TID_CONTROL AUTHID CURRENT_USER
IS
 /******************************************************************************
*Ver     Date         Author             Description
  *---- ----------  ---------------    ------------------------------------

*F386377   19/10/2021 Nitin R            Cardholders spend control-MCC and Merchant level controls at card level 
CPP-236  23-01-2026    Abhishek N       MCC/MID/TID restriction on device level
****************************************************************************************************************************/
LV_PROGRAM_NAME BATCH_TRACE.PROGRAM_NAME%TYPE ;
LV_MODULE_CODE VARCHAR2 (4) := 'SCR';
EX_ERROR EXCEPTION;



--FNC_AUTH_VALIDATE_MID_TID
FUNCTION FNC_AUTH_VALIDATE_MID_TID(
    P_DEVICE_NUMBER IN DEVICE.DEVICE_NUMBER%TYPE,
    P_NETWORK_CODE IN VARCHAR2,
    P_MERCHANT_TYPE IN VARCHAR2,
    P_COUNTRY_CODE IN TRANSACTIONS.ACQUIRING_COUNTRY_CODE%TYPE,
    P_TRANSACTION_CURRENCY IN TRANSACTIONS.TRANSACTION_CURRENCY%TYPE,
    P_TERMINAL_ID             IN VARCHAR2,
    P_ACQUIRER_ID             IN VARCHAR2,
    P_MERCHANT_ID             IN VARCHAR2,
    P_POS_DATA IN TRANSACTIONS.POS_DATA%TYPE,
    P_ERROR_CODE  IN OUT   VARCHAR2
    )
RETURN NUMBER;

--validate given request
FUNCTION FNC_MID_TID_VALIDATION(
    P_SCR_OBJ     IN SCR_OBJECT,
    PV_DBOP       OUT VARCHAR2,    
    PV_ERROR_CODE OUT VARCHAR2,
    PV_ERROR_DESC OUT VARCHAR2)
  RETURN NUMBER;  

--insertion in device_mid_tid table
  FUNCTION INST_DEVICE_MID_TID(
    pv_bank_code VARCHAR2,
    pv_DEVICE_NUMBER VARCHAR2,
    pv_CHANNEL VARCHAR2,
    pv_REC_TYPE VARCHAR2,
    pv_MERCH_ID VARCHAR2,
    pv_ACQ_ID VARCHAR2,
    pv_MCC VARCHAR2,
    pv_USER_CREATE VARCHAR2,
    PV_ERROR_CODE OUT VARCHAR2,
    PV_ERROR_DESC OUT VARCHAR2,
    PV_DBOP VARCHAR2,
    pv_terminal_id VARCHAR2 default null--CPP-236
)
RETURN NUMBER;

--Service request for device control
FUNCTION FNC_SR_SET_MID_TID(
     P_SCR_OBJ  IN            SCR_OBJECT,
     PV_ERROR_CODE            OUT VARCHAR2,
     PV_ERROR_DESC            OUT VARCHAR2)
RETURN NUMBER;


END PKG_TXN_MID_TID_CONTROL;