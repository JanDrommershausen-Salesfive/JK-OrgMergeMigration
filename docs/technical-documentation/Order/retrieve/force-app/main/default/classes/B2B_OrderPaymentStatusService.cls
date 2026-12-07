/**
 * @description       :
 * @author            : Simonas Balčius
 * @group             :
 * @last modified on  : 01-15-2025
 * @last modified by  : Simonas Balčius
**/
public with sharing class B2B_OrderPaymentStatusService {

    public static final B2B_OrderPaymentProviderController.PaymentResponse authorizedResponse {
        get {
            if (authorizedResponse == null) {
                authorizedResponse = new B2B_OrderPaymentProviderController.PaymentResponse();
                authorizedResponse.resultCode = B2B_OrderPaymentProviderController.RESULT_AUTHORISED;
            }
            return authorizedResponse;
        }
        set;
    }

    @InvocableMethod(Label='Check Payment Status' callout=true)
    public static void checkPaymentStatus(List<Id> orderIds) {
        List<Order> ordersToUpdate = new List<Order>();
        for (Order anOrder : [ SELECT Id, SAP_EvTokenId__c, PaymentSessionId__c, SAP_PaymentChecksCount__c FROM Order WHERE Id IN :orderIds ]) {
            if (SapApi_GetPaymentStatus.isConfirmed(anOrder.SAP_EvTokenId__c)) {
                B2B_OrderPaymentProviderController.capturePayment(anOrder.PaymentSessionId__c, authorizedResponse);
            } else {
                scheduleNextPaymentCheck(anOrder);
                ordersToUpdate.add(anOrder);
            }
        }
        List<Database.SaveResult> saveErrors = new List<Database.SaveResult>();
        for (Database.SaveResult result : Database.update(ordersToUpdate, false)) {
            if (!result.isSuccess()) {
                saveErrors.add(result);
            }
        }
        if (!saveErrors.isEmpty()) {
            Logger.error('Check Payment Status Errors', saveErrors);
            Logger.saveLog();
        }
    }

    public static void scheduleNextPaymentCheck(Order anOrder) {
        anOrder.SAP_PaymentChecksCount__c = anOrder.SAP_PaymentChecksCount__c ?? 0;
        Integer delayInMinutes = getPaymentCheckDelayMinutes(anOrder.SAP_PaymentChecksCount__c += 1);
        if (delayInMinutes == null) {
            anOrder.Status = OrderService.STATUS_ORDER_CANCELLED;
            anOrder.Cancellation_Reason__c = OrderService.CANCELLATION_REASON_PAYMENT_NOT_RECEIVED;
            anOrder.SAP_NextPaymentCheck__c = null;
        } else {
            anOrder.SAP_NextPaymentCheck__c = System.now().addMinutes(delayInMinutes);
        }
    }

    public static Integer getPaymentCheckDelayMinutes(Decimal numberOfTries) {
        switch on numberOfTries.intValue() {
            when 1, 2, 3  {
                return 10;
            }
            when 4 {
                return 30;
            }
            when else {
                return null;
            }
        }
    }
}