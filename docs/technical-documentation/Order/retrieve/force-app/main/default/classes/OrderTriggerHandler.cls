/**
 * @description       :
 * @author            : Simonas Balčius
 * @group             :
 * @last modified on  : 11-21-2024
 * @last modified by  : Iris Parruca
 **/
public without sharing class OrderTriggerHandler extends TriggerHandler {
  private List<Order> newRecords;
  private List<Order> oldRecords;
  private Map<Id, Order> newRecordsMap;
  private Map<Id, Order> oldRecordsMap;

  public OrderTriggerHandler() {
    super();
    this.newRecords = Trigger.new;
    this.oldRecords = Trigger.old;
    this.newRecordsMap = (Map<Id, Order>) Trigger.newMap;
    this.oldRecordsMap = (Map<Id, Order>) Trigger.oldMap;
  }

  public override void beforeinsert() {
    this.checkAndAssignSelectedShippingAddress();
  }

  public override void beforeUpdate() {
    this.checkAndAssignSelectedShippingAddress();
    this.checkOrderPaymentStatus();
    this.mapSapStatusToOrderStatusCompleteProccessedAndCancelled();
    this.initiateSapTransmission();
  }

  public override void afterUpdate() {
    B2B_SapOrderService.filterAndSendToSap(this.newRecords, this.oldRecordsMap);
    B2B_SapOrderService.filterAndSyncOrderSummaryStatus(
      this.newRecordsMap,
      this.oldRecordsMap
    );
  }

  private void checkAndAssignSelectedShippingAddress() {
    Set<Id> selectedShippingAddressIds = new Set<Id>();
    for (Order anOrder : this.newRecords) {
      if (String.isNotBlank(anOrder.SAP_SelectedShippingAddressId__c)) {
        selectedShippingAddressIds.add(
          (Id) anOrder.SAP_SelectedShippingAddressId__c
        );
      }
    }
    Map<Id, ContactPointAddress> contactPointAddressesById = new Map<Id, ContactPointAddress>(
      [
        SELECT Id
        FROM ContactPointAddress
        WHERE Id IN :selectedShippingAddressIds
      ]
    );
    for (Order anOrder : this.newRecords) {
      if (
        contactPointAddressesById.containsKey(
          anOrder.SAP_SelectedShippingAddressId__c
        )
      )
        anOrder.SAP_SelectedShippingAddress__c = anOrder.SAP_SelectedShippingAddressId__c;
    }
  }

  private void checkOrderPaymentStatus() {
    Set<Id> activatedOrWaitingPaymentOrderIds = new Set<Id>();
    for (Order newOrder : this.newRecords) {
      Order oldOrder = this.oldRecordsMap.get(newOrder.Id);
      Boolean isNowActivated =
        newOrder.Status == OrderService.STATUS_ACTIVATED &&
        oldOrder.Status == OrderService.STATUS_DRAFT;
      if (
        isNowActivated ||
        newOrder.Status == OrderService.STATUS_WAITING_PAYMENT_CONFIRMATION
      ) {
        activatedOrWaitingPaymentOrderIds.add(newOrder.Id);
      }
    }
    List<PaymentGroup> paymentGroups = [
      SELECT
        Id,
        SourceObjectId,
        (
          SELECT Id
          FROM PaymentAuthorizations
          WHERE
            PaymentGateway.PaymentGatewayName = :Test.isRunningTest()
              ? ''
              : 'Adyen'
            AND Balance > 0
        )
      FROM PaymentGroup
      WHERE SourceObjectId IN :activatedOrWaitingPaymentOrderIds
    ];
    for (PaymentGroup pg : paymentGroups) {
      Order newOrder = this.newRecordsMap.get(pg.SourceObjectId);
      List<PaymentAuthorization> authorizationsWithBalance = pg.PaymentAuthorizations;
      if (authorizationsWithBalance.isEmpty()) {
        if (!Auth.CommunitiesUtil.isGuestUser()) {
          newOrder.Status = OrderService.STATUS_PAYMENT_RECEIVED;
        }
      } else {
        newOrder.Status = OrderService.STATUS_WAITING_PAYMENT_CONFIRMATION;
      }
    }
  }

  private void mapSapStatusToOrderStatusCompleteProccessedAndCancelled() {
    for (Order newOrder : this.newRecords) {
      Order oldOrder = this.oldRecordsMap.get(newOrder.Id);

      if (newOrder.SAP_OrderStatus__c == oldOrder.SAP_OrderStatus__c) {
        continue;
      }

      if (newOrder.SAP_OrderStatus__c == OrderService.STATUS_SAP_PROCESSING) {
        newOrder.Status = OrderService.STATUS_PROCESSING;
      } else if (
        newOrder.SAP_OrderStatus__c ==
        OrderService.STATUS_SAP_FULLY_PROCESSED ||
        newOrder.SAP_OrderStatus__c ==
        OrderService.STATUS_SAP_FULLY_PROCESSED_WITH_RETURN
      ) {
        newOrder.Status = OrderService.STATUS_COMPLETE;
      } else if (
        newOrder.SAP_OrderStatus__c == OrderService.STATUS_SAP_CANCELED ||
        newOrder.SAP_OrderStatus__c == OrderService.STATUS_SAP_CANCELLED
      ) {
        newOrder.Status = OrderService.STATUS_ORDER_CANCELLED;
      }
    }
  }

  private void initiateSapTransmission() {
    for (Order order : this.newRecords) {
      if (shouldSendOrderToSap(order, this.oldRecordsMap.get(order.Id))) {
        order.SAP_TransmissionStatus__c = B2B_SapOrderService.INTEGRATION_STATUS_PENDING;
      }
    }
  }

  /**
   * Decide if the order should be sent to SAP.
   * The order should be sent to SAP if:
   * Status changes and is an Activated Purchase Order or Status changes to Payment Received
   * @param newOder Updated order
   * @param oldOrder previous Order
   * @return  `Boolean` result if the order should be sent to SAP
   */
  @TestVisible
  private static Boolean shouldSendOrderToSap(Order newOder, Order oldOrder) {
    if (
      newOder.Status == oldOrder.Status ||
      newOder.SAP_TransmissionStatus__c == 'Stop' ||
      String.isBlank(newOder.SalesStoreId)
    ) {
      return false;
    }
    if (String.isNotBlank(newOder.PoNumber)) {
      return newOder.Status == OrderService.STATUS_ACTIVATED;
    }
    return newOder.Status == OrderService.STATUS_PAYMENT_RECEIVED;
  }

  // private void updateStoreCredit(){

  //     List<Id> orderIds = new List<Id>();
  //     List<Id> accountIds = new List<Id>();
  //     List<Id> storeIds = new List<Id>();

  //     for(Order order : this.newRecords){
  //         if(String.isNotBlank(order.SalesStoreId) && order.Status == 'Activated') {
  //             orderIds.add(order.Id);
  //             accountIds.add(order.AccountId);
  //             storeIds.add(order.SalesStoreId);
  //         }
  //     }

  //     List<OrderAdjustmentGroup> orderAdjustments = [SELECT Id, OrderId, Description, AdjustmentValue FROM OrderAdjustmentGroup WHERE OrderId IN :orderIds AND AdjustmentValue > 0];
  //     Map<Id, B2B_Store_Credit__c> storeCredits = new Map<Id, B2B_Store_Credit__c>([SELECT Id, B2B_Account__c, B2B_Store__c FROM B2B_Store_Credit__c WHERE B2B_Account__c IN :accountIds  AND B2B_Store__c IN :storeIds]);

  //     if(!storeCredits.isEmpty()) {

  //         List<B2B_Credit__c> credits = [SELECT Id, B2B_Current_Balance__c FROM B2B_Credit__c WHERE B2B_Store_Credit__c IN :storeCredits.keySet() AND B2B_Valid_Until__c >= TODAY ORDER BY B2B_Valid_Until__c];

  //         Map<Id, List<B2B_Credit__c>> creditsMap = new Map<Id, List<B2B_Credit__c>>();
  //         for(B2B_Credit__c credit : credits) {
  //             if(!creditsMap.containsKey(credit.B2B_Store_Credit__c)) {
  //                 creditsMap.put(credit.B2B_Store_Credit__c, new List<B2B_Credit__c>());
  //             } else  {
  //                 creditsMap.get(credit.B2B_Store_Credit__c).add(credit);
  //             }
  //         }

  //         List<B2B_Credit__c> creditsToUpdate = new List<B2B_Credit__c>();
  //         List<B2B_Credit_History__c> creditHistories = new List<B2B_Credit_History__c>();

  //         for(OrderAdjustmentGroup orderAdjustment : orderAdjustments) {
  //             if(orderAdjustment.Description == 'Store Credit') {
  //                 Order order = this.newRecordsMap.get(orderAdjustment.OrderId);

  //                 for(B2B_Store_Credit__c storeCredit : storeCredits.values()){
  //                     if(order.AccountId == storeCredit.B2B_Account__c && order.SalesStoreId == storeCredit.B2B_Store__c){
  //                         Decimal creditUsed = orderAdjustment.AdjustmentValue;

  //                         for(B2B_Credit__c credit : creditsMap.get(storeCredit.Id)) {

  //                             if(credit.B2B_Current_Balance__c >= creditUsed) {
  //                                 Decimal oldBalance = credit.B2B_Current_Balance__c;
  //                                 credit.B2B_Current_Balance__c -= creditUsed;
  //                                 creditsToUpdate.add(credit);
  //                                 creditHistories.add(new B2B_Credit_History__c(
  //                                     B2B_Credit__c = credit.Id,
  //                                     B2B_Previous_Balance__c = oldBalance,
  //                                     B2B_Remaining_Balance__c = credit.B2B_Current_Balance__c
  //                                 ));
  //                                 break;

  //                             } else {
  //                                 Decimal oldBalance = credit.B2B_Current_Balance__c;
  //                                 credit.B2B_Current_Balance__c = 0;
  //                                 creditsToUpdate.add(credit);
  //                                 creditHistories.add(new B2B_Credit_History__c(
  //                                     B2B_Credit__c = credit.Id,
  //                                     B2B_Previous_Balance__c = oldBalance,
  //                                     B2B_Remaining_Balance__c = credit.B2B_Current_Balance__c
  //                                 ));
  //                                 creditUsed -= oldBalance;
  //                             }
  //                         }
  //                     }
  //                 }
  //             }
  //         }

  //         if(!creditsToUpdate.isEmpty()) {
  //             Database.update(creditsToUpdate, false);
  //         }

  //         if(!creditHistories.isEmpty()) {
  //             Database.insert(creditHistories, false);
  //         }

  //     }
  // }
}