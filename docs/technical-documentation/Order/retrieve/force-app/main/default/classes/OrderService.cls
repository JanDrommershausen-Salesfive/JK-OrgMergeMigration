public inherited sharing class OrderService {
  public static final String STATUS_DRAFT = 'Draft';
  public static final String STATUS_ACTIVATED = 'Activated';
  public static final String STATUS_WAITING_PAYMENT_CONFIRMATION = 'Waiting for Payment Confirmation';
  public static final String STATUS_PAYMENT_RECEIVED = 'Payment Received';
  public static final String STATUS_ORDER_CANCELLED = 'Order cancelled';

  public static final String CANCELLATION_REASON_PAYMENT_NOT_RECEIVED = 'Payment not Received';
  public static final String CANCELLATION_REASON_BY_CUSTOMER = 'Cancelled by Customer';
  public static final String CANCELLATION_REASON_BY_SYSTEM = 'Cancelled by System';

  public static final String STATUS_SAP_CREATED = 'Order created';
  public static final String STATUS_SAP_PROCESSING = 'Order processing';
  public static final String STATUS_SAP_FULLY_PROCESSED = 'Order fully processed';
  public static final String STATUS_SAP_FULLY_PROCESSED_WITH_RETURN = 'Order fully processed with partial return';
  public static final String STATUS_SAP_CANCELED = 'Order canceled';
  public static final String STATUS_SAP_CANCELLED = 'Order cancelled';
  public static final String STATUS_PROCESSING = 'Processing';
  public static final String STATUS_COMPLETE = 'Complete';

  public static Set<String> PAYMENT_CHECK_STATUSES = new Set<String>{
    STATUS_ACTIVATED,
    STATUS_WAITING_PAYMENT_CONFIRMATION
  };

  public static Set<String> SUMMARY_SYNCED_STATUSES = new Set<String>{
    STATUS_WAITING_PAYMENT_CONFIRMATION,
    STATUS_PAYMENT_RECEIVED,
    STATUS_ORDER_CANCELLED
  };

  public static OrderSummary findCancellableOrderSummary(Id orderSummryId) {
    return [
      SELECT
        Id,
        OriginalOrderId,
        OriginalOrder.Id,
        OriginalOrder.Status,
        OriginalOrder.OrderReferenceNumber,
        OriginalOrder.SAP_Id__c,
        OriginalOrder.SAP_OrderStatus__c
      FROM OrderSummary
      WHERE
        Id = :orderSummryId
        AND (OriginalOrder.Status = :STATUS_WAITING_PAYMENT_CONFIRMATION
        OR OriginalOrder.SAP_Id__c != NULL)
      LIMIT 1
    ] ?? null;
  }

  @AuraEnabled
  public static Map<String, Object> getOrderCancelStatus(
    Id orderSummryId,
    Boolean includeSummary
  ) {
    Assert.isTrue(
      String.isNotBlank(orderSummryId),
      'orderSummryId is required'
    );
    OrderSummary summary = findCancellableOrderSummary(orderSummryId);
    String orderStatus = summary?.OriginalOrder.Status;
    String sapOrderStatus = summary?.OriginalOrder.SAP_OrderStatus__c;
    Boolean isButtonVisible =
      sapOrderStatus != STATUS_SAP_CANCELED &&
      sapOrderStatus != STATUS_ORDER_CANCELLED;
    Boolean isButtonDisabled =
      String.isNotBlank(sapOrderStatus) && sapOrderStatus != STATUS_SAP_CREATED;
    if (
      orderStatus == STATUS_WAITING_PAYMENT_CONFIRMATION &&
      String.isBlank(sapOrderStatus)
    ) {
      isButtonVisible = true;
      isButtonDisabled = false;
    }
    Map<String, Object> result = new Map<String, Object>{
      'isButtonVisible' => isButtonVisible,
      'isButtonDisabled' => isButtonDisabled,
      'buttonHelpText' => isButtonDisabled
        ? System.Label.B2B_CancelOrder_CantCancelOrder
        : '',
      'canCancelOrder' => isButtonVisible && !isButtonDisabled
    };
    if (includeSummary == true) {
      result.put('summary', summary);
    }
    return result;
  }

  @AuraEnabled
  public static void cancelSapOrder(Id orderSummaryId) {
    Map<String, Object> result = getOrderCancelStatus(orderSummaryId, true);
    if (result.get('canCancelOrder') != true) {
      throw new AuraHandledException(Label.B2B_CancelOrder_CanNotCancelOrder);
    }
    OrderSummary summary = (OrderSummary) result.get('summary');
    Order canceledOrder = new Order(
      Id = summary.OriginalOrderId,
      Status = STATUS_ORDER_CANCELLED,
      Cancellation_Reason__c = CANCELLATION_REASON_BY_CUSTOMER
    );
    try {
      if (String.isNotBlank(summary.OriginalOrder.SAP_Id__c)) {
        SapApi_CancelOrder.ResponseDto response = SapApi_CancelOrder.send(
          summary.OriginalOrder
        );
        canceledOrder.SAP_OrderStatus__c = STATUS_ORDER_CANCELLED;
        canceledOrder.SAP_TransmissionStatus__c = B2B_SapOrderService.INTEGRATION_STATUS_SUCCESS;
        canceledOrder.SAP_TransmissionError__c = '';
        canceledOrder.SAP_TransmissionDate__c = System.now();
      }
      update canceledOrder;
    } catch (Exception e) {
      Logger.error('Could not cancel the Order', e)
        .setRecordId(canceledOrder.Id);
      throw new AuraHandledException(System.Label.B2B_CancelOrder_SapException);
    } finally {
      Logger.saveLog();
    }
  }
}