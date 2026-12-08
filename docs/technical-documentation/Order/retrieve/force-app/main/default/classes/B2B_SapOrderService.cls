/**
 * @description       :
 * @author            : Simonas Balčius
 * @group             :
 * @last modified on  : 11-25-2024
 * @last modified by  : Manuel Ulowetz
**/
public inherited sharing class B2B_SapOrderService {

    public static final String INTEGRATION_STATUS_PENDING = 'Pending';
    public static final String INTEGRATION_STATUS_SUCCESS = 'Transmitted';
    public static final String INTEGRATION_STATUS_FAILED = 'Error';

    public static final Set<Id> SAP_PROMOTION_IDS {
        get {
            return SAP_PROMOTION_IDS == null
                ? SAP_PROMOTION_IDS = new Map<Id, SObject>([SELECT Id FROM Promotion WHERE SAP_Condition__c != '']).keySet()
                : SAP_PROMOTION_IDS;
        }
        set;
    }

    @testVisible
    private static OrderSelector ordersSelector = new OrderSelector();
    @testVisible
    private static OrderSummarySelector orderSummariesSelector = new OrderSummarySelector();
    @testVisible
    private static SapOrderConverter converter = new SapOrderConverter();
    @testVisible
    private static B2B_WebStoreCatalogRepository storeCatalogRepository = new B2B_WebStoreCatalogRepository();

    // Holds sent records ids in case of trigger firing multiple times
    @TestVisible
    private static Set<Id> sentOrderIds = new Set<Id>();

    /**
     * Method used to send Order to SAP when applicable
     * @param orders
     * @return `Set<Id>`
     */
    public static Set<Id> filterAndSendToSap(List<Order> orders, Map<Id, Order> oldRecordsMap) {
        Set<Id> recordIdsToSend = new Set<Id>();
        for (Order anOrder : orders) {
            if (sentOrderIds.contains(anOrder.Id)) {
                continue;
            }
            Boolean isStatusChangedToPending = anOrder.SAP_TransmissionStatus__c == INTEGRATION_STATUS_PENDING && anOrder.SAP_TransmissionStatus__c != oldRecordsMap.get(anOrder.Id).SAP_TransmissionStatus__c;
            if (isStatusChangedToPending && String.isNotBlank(anOrder.SalesStoreId) && String.isBlank(anOrder.SAP_Id__c)) {
                recordIdsToSend.add(anOrder.Id);
            }
        }
        B2B_SapOrderService.enqueueSendOrders(recordIdsToSend);
        return recordIdsToSend;
    }

    /**
     * Method used to update Order Summary Status based on SAP status
     * @param newRecordsMap
     * @param oldRecordsMap
     */
    public static void filterAndSyncOrderSummaryStatus(Map<Id, Order> newRecordsMap, Map<Id, Order> oldRecordsMap) {
        Map<Id, String> summaryStatusByOrderId = new Map<Id, String>();
        for (Order order : newRecordsMap.values()) {
            Order oldOrder = oldRecordsMap.get(order.Id);
            if (order.Status != oldOrder.Status && OrderService.SUMMARY_SYNCED_STATUSES.contains(order.Status)) {
                summaryStatusByOrderId.put(order.Id, order.Status);
            } else if (order.SAP_OrderStatus__c != oldRecordsMap.get(order.Id).SAP_OrderStatus__c) {
                summaryStatusByOrderId.put(order.Id, order.SAP_OrderStatus__c);
            }
        }
        List<OrderSummary> orderSummaries = orderSummariesSelector.findRecordsByOriginalOrderIds(summaryStatusByOrderId.keySet());
        for (OrderSummary os : orderSummaries) {
            os.Status = summaryStatusByOrderId.get(os.OriginalOrderId);
        }
        update orderSummaries;
    }

    private static void enqueueSendOrders(Set<Id> recordIds) {
        if (!recordIds.isEmpty()) {
            System.enqueueJob(new SendOrdersQueueable(recordIds));
            sentOrderIds.addAll(sentOrderIds);
        }
    }

    @SuppressWarnings('PMD.ApexCRUDViolation')
    private static void sendOrders(Set<Id> recordIds) {
        List<Order> records = ordersSelector.findRecords(recordIds);
        // Initialize Web Store Catalog Repository
        storeCatalogRepository.addWebStoreIds(records, Order.SalesStoreId);
        storeCatalogRepository.findCatalogs();
        // Process and map Order records to DTOs
        for (Order anOrder : records) {
            performOrderTransmission(anOrder);
        }
        List<Database.SaveResult> errors = new List<Database.SaveResult>();
        for (Database.SaveResult saveResult : Database.update(records, false)) {
            if (!saveResult.isSuccess()) {
                errors.add(saveResult);
            }
        }
        if (!errors.isEmpty()) {
            Logger.error('Error Updating Order', errors).addTag(B2B_SapOrderService.class.getName());
        }
        Logger.saveLog();
    }

    private static void performOrderTransmission(Order anOrder) {
        try {
            OrderCreationResult creationResult = new OrderCreationResult(
                B2B_SapOrderService.sendOrderToSAP(anOrder)
            );
            if (!creationResult.isCreated) {
                throw new IllegalArgumentException('Order was not created successfully');
            }
            anOrder.SAP_Id__c = creationResult.id;
            anOrder.SAP_Environment__c = creationResult.environmnet;
            setOrderSentSucessfully(anOrder);
        } catch (SapApi.SapException e) {
            Logger.error('Sap Exception', anOrder, e).addTag(B2B_SapOrderService.class.getName());
            setOrderSentError(anOrder, e.getMessage());
        } catch (Exception e) {
            Logger.error('Error Sending Order To Sap', anOrder, e).addTag(B2B_SapOrderService.class.getName());
            setOrderSentError(anOrder, e.getMessage() + e.getStackTraceString());
        }
    }

    private static SapApi_SendOrder.ResponseDto sendOrderToSAP(Order anOrder) {
        SapApi_SendOrder.OrderDto orderDto = B2B_SapOrderService.converter.convert(anOrder);
        orderDto = converter.applyValues(
            orderDto, B2B_SapOrderService.storeCatalogRepository.getProductCatalog(anOrder.SalesStoreId)
        );
        return (SapApi_SendOrder.ResponseDto) SapApi_SendOrder.send(orderDto);
    }

    private static void setOrderSentSucessfully(Order anOrder) {
        anOrder.SAP_TransmissionStatus__c = INTEGRATION_STATUS_SUCCESS;
        anOrder.SAP_TransmissionError__c = '';
        anOrder.SAP_TransmissionDate__c = System.now();
    }

    private static void setOrderSentError(Order anOrder, String error) {
        anOrder.SAP_TransmissionStatus__c = INTEGRATION_STATUS_FAILED;
        if (error != null)
        {
            anOrder.SAP_TransmissionError__c = error.left(Order.SAP_TransmissionError__c.getDescribe().getLength());
        }
        anOrder.SAP_TransmissionDate__c = System.now();
    }

    public virtual inherited sharing class OrderSelector {
        public virtual List<Order> findRecords(Set<Id> recordIds) {
            List<Order> orders = [
                SELECT
                    Id,
                    OrderNumber,
                    SalesStoreId,
                    SalesStore.Name,
                    OrderReferenceNumber,
                    PoNumber,
                    AccountId,
                    Account.Name,
                    Account.SC_CustomerNumber__c,
                    SAP_ShippingPartnerId__c,
                    SAP_BillingPartnerId__c,
                    SAP_SelectedShippingAddress__c,
                    SAP_SelectedShippingAddress__r.Name,
                    TYPEOF SAP_SelectedShippingAddress__r.Parent
                        WHEN Account THEN Name, BillingCountryCode, SAP_VatId__c
                        WHEN Individual THEN Name
                    END,
                    SAP_SelectedShippingAddress__r.SapIntegrationId__c,
                    SAP_SelectedShippingAddress__r.SapPartnerId__c,
                    SAP_SelectedShippingAddress__r.SAP_VatId__c,
                    SAP_SelectedShippingAddress__r.AddressType,
                    SAP_SelectedShippingAddress__r.AddressFirstName,
                    SAP_SelectedShippingAddress__r.AddressLastName,
                    SAP_SelectedShippingAddress__r.PhoneNumber__c,
                    SAP_SelectedShippingAddress__r.CompanyName,
                    SAP_SelectedShippingAddress__r.Country,
                    SAP_SelectedShippingAddress__r.CountryCode,
                    SAP_SelectedShippingAddress__r.State,
                    SAP_SelectedShippingAddress__r.StateCode,
                    SAP_SelectedShippingAddress__r.City,
                    SAP_SelectedShippingAddress__r.Street__c,
                    SAP_SelectedShippingAddress__r.House_Number__c,
                    SAP_SelectedShippingAddress__r.PostalCode,
                    CreatedBy.Name,
                    CreatedBy.Contact.SC_PartnerID__c,
                    ActivatedDate,
                    EffectiveDate,
                    TotalProductAdjDistAmount,
                    SAP_CompleteDeliveryOption__c,
                    CustomerReferenceNumber__c,
                    TYPEOF Owner WHEN User THEN LanguageLocaleKey END,
                    (
                        SELECT
                            Id,
                            PhoneNumber,
                            DeliveryInstructions,
                            SAP_SpecialServices__c,
                            OrderDeliveryMethod.Carrier,
                            OrderDeliveryMethod.ReferenceNumber
                            FROM OrderDeliveryGroups
                    ),
                    (
                        SELECT Id, EvTokenId__c
                        FROM B2B_Payment_Sessions__r
                        WHERE Status__c =: B2B_PaymentSessionService.STATUS_PAID
                        ORDER BY CreatedDate DESC
                    ),
                    (
                        SELECT
                            Id,
                            AdjustmentCauseId,
                            AdjustmentCause.Name,
                            Amount
                        FROM OrderItemAdjustmentLineItems
                    ),
                    (
                        SELECT
                            Id,
                            Type, // Order item categroy ?
                            OrderDeliveryGroupId,
                            OrderDeliveryGroup.DesiredDeliveryDate,
                            Product2Id,
                            Order.EffectiveDate,
                            Product2.ProductCode,
                            Product2.QuantityUnitOfMeasure,
                            Product2.Family, // Order item categroy ?
                            Product2.IsShippingProduct__c,
                            toLabel(Product2.Name),
                            toLabel(Product2.B2B_DisplayName__c),
                            // quality level ?
                            // requesteddeliverydate ?
                            Quantity,
                            RoundedLineAmount,
                            TotalLineAdjustmentAmount, // Product Adjustments with Tax - line level discount,
                            TotalAdjustmentAmount,
                            TotalPrice,
                            (
                                SELECT
                                    Id,
                                    AdjustmentCauseId,
                                    AdjustmentCause.Name,
                                    Amount
                                FROM OrderItemAdjustmentLineItems
                            )
                        FROM OrderItems
                        ORDER BY Index__c ASC
                    )
                FROM Order
                WHERE Id IN :recordIds
            ];
            return orders;
        }
    }

    public virtual inherited sharing class OrderSummarySelector {
        public virtual List<OrderSummary> findRecordsByOriginalOrderIds(Set<Id> originalOrderIds) {
            return [ SELECT Id, OriginalOrderId FROM OrderSummary WHERE OriginalOrderId IN :originalOrderIds ];
        }
    }

    public class SapOrderConverter {
        public SapApi_SendOrder.OrderDto convert(Order order) {
            SapApi_SendOrder.OrderDto orderDto = new SapApi_SendOrder.OrderDto();
            orderDto.language = ((User)order.Owner).LanguageLocaleKey;
            orderDto.orderDate = this.formatDate(order.ActivatedDate);
            orderDto.requestedDeliveryDate = this.formatDate(order.EffectiveDate);
            orderDto.orderNumber = order.OrderReferenceNumber; // eg. QR3TK-53YNY-AWVQQ-YGDLG
            //orderDto.paymentTerm = ''; //default value 'L370'
            orderDto.promotionCode = '';
            orderDto.creditBalance = toSapCurrencyAmount(0);
            // orderDto.shippingType = ''; // leave default value - 01 - for now
            orderDto.shippingType = findShippingType(order.OrderItems) ?? '01';
            orderDto.orderDiscount = toSapCurrencyAmount(
                getDiscountAmountWithoutSapDiscounts(order, Schema.Order.TotalProductAdjDistAmount)
            );
            orderDto.orderDiscountReason = getDiscountReasonString(order);
            for (OrderItem item : order.OrderItems) {
                if (item.Product2.IsShippingProduct__c) {
                    orderDto.shippingCosts = toSapCurrencyAmount(item.RoundedLineAmount);
                }
            }
            orderDto.orderUUID = order.Id;
            orderDto.completeDeliveryFlag = order.SAP_CompleteDeliveryOption__c;
            orderDto.paymentTokenId = order.B2B_Payment_Sessions__r.isEmpty() ? '' : order.B2B_Payment_Sessions__r[0].EvTokenId__c;
            orderDto.customerReferenceName = order.CreatedBy.Name;
            orderDto.customerReferenceName = order.CreatedBy.Name.abbreviate(48);
            orderDto.customerReferenceName = order.CreatedBy.Name.abbreviate(35);
            orderDto.customerReferenceNumber = order.CustomerReferenceNumber__c;

            OrderDeliveryGroup deliveryGroup = order.OrderDeliveryGroups.isEmpty() ? null : order.OrderDeliveryGroups[0];
            OrderDeliveryMethod deliveryMethod = deliveryGroup?.OrderDeliveryMethod;
            String carrier = deliveryMethod?.Carrier;
            Integer index = 1;
            for (OrderItem item : order.OrderItems) {
                // Only non-shipping products or US Freight Shipping products to be included
                Boolean isUsFreightShippingProduct = order.SalesStore.Name == 'US Shop' && carrier == 'FedEx';
                if (item.Product2.IsShippingProduct__c == false || isUsFreightShippingProduct) {
                    SapApi_SendOrder.OrderItemDto itemDto = this.convert(deliveryMethod, item, index++);
                    orderDto.items.add(itemDto);
                }
            }
            orderDto.addSoldToParty(order.Account.SC_CustomerNumber__c);
            orderDto.addBillToParty(order.SAP_BillingPartnerId__c);
            orderDto.addShipToParty(order.SAP_SelectedShippingAddress__r);
            orderDto = this.applyUsShopValues(order, orderDto);
            return orderDto;
        }

        public SapApi_SendOrder.OrderDto applyUsShopValues(Order anOrder, SapApi_SendOrder.OrderDto orderDto) {
            if (anOrder.SalesStore.Name != 'US Shop') {
                return orderDto;
            }
            OrderDeliveryGroup shippingGroup = !anOrder.OrderDeliveryGroups.isEmpty() ? anOrder.OrderDeliveryGroups[0] : null;
            if (shippingGroup == null) {
                return orderDto;
            }
            orderDto.shippingCosts = toSapCurrencyAmount(0);
            OrderDeliveryMethod shippingMethod = shippingGroup.OrderDeliveryMethod;
            Logger.debug('applyUsShopValues Carrier: ' + shippingMethod?.Carrier);
            if (shippingMethod.Carrier == 'FedEx') {
                B2B_SapOrderSimulateService.FreightServiceKey serviceKey = new B2B_SapOrderSimulateService.FreightServiceKey(
                    shippingMethod.ReferenceNumber
                );
                orderDto.incoterms = serviceKey.id;
                orderDto.specialFreightServices = shippingGroup.SAP_SpecialServices__c?.replaceAll(';', ', ') ?? '';
                orderDto.shippingSaturdayOption = serviceKey.isSaturday;
                orderDto.addShippingPartner(serviceKey.supplierNumber);
            }
            if (String.isNotBlank(orderDto.paymentTokenId)) {
                orderDto.paymentTerm = 'L360';
            }
            orderDto.shippingType = String.isBlank(orderDto.incoterms) ? orderDto.shippingType : '';
            orderDto.shippingAdditionalNotes = shippingGroup.DeliveryInstructions ?? '';
            orderDto.shippingContactPhone = shippingGroup.PhoneNumber ?? '';
            orderDto.paymentCard = '';
            return orderDto;
        }

        public SapApi_SendOrder.OrderDto applyValues(SapApi_SendOrder.OrderDto orderDto, ProductCatalog catalog) {
            orderDto.salesOrg_c = catalog.SalesOrg__c ?? '';
            orderDto.distributionChannel_c = catalog.DistributionChannel__c ?? '';
            orderDto.division_c = catalog.SalesDivision__c ?? '';
            return orderDto;
        }


        private SapApi_SendOrder.OrderItemDto convert(OrderDeliveryMethod deliveryMethod, OrderItem orderItem, Integer index) {
            SapApi_SendOrder.OrderItemDto orderItemDto = new SapApi_SendOrder.OrderItemDto();
            orderItemDto.itemId = String.valueOf(index);
            orderItemDto.qualityLevel = '';
            orderItemDto.quantity = orderItem.Quantity?.toString() ?? '0';
            orderItemDto.unitOfMeasure = orderItem.Product2.QuantityUnitOfMeasure ?? '';
            if (deliveryMethod?.Carrier == 'FedEx' && orderItem.Product2.IsShippingProduct__c) {
                orderItemDto.itemSalesText = 'Freight';
                orderItemDto.itemPrice = toSapCurrencyAmount(0);
                orderItemDto.itemDiscount = toSapCurrencyAmount(0);
                orderItemDto.itemDiscountedPrice = toSapCurrencyAmount(0);
                orderItemDto.itemTotal = toSapCurrencyAmount(0);
                orderItemDto.itemDiscountTotal = toSapCurrencyAmount(0);
                orderItemDto.itemShippingTotal = toSapCurrencyAmount(orderItem.RoundedLineAmount);
                B2B_SapOrderSimulateService.FreightServiceKey serviceKey = new B2B_SapOrderSimulateService.FreightServiceKey(
                    deliveryMethod.ReferenceNumber
                );
                orderItemDto.productId_c = serviceKey.productCode; // Matnr is sent in ReferenceNumber for US Shop shipping products
                return orderItemDto;
            }
            orderItemDto.productId_c = orderItem.Product2?.ProductCode ?? '';
            //orderItemDto.requestedDeliveryDate = this.formatDate(orderItem.OrderDeliveryGroup?.DesiredDeliveryDate);
            orderItemDto.itemShippingTotal = toSapCurrencyAmount(0);
            if (orderItem.Quantity == 0) {
                orderItemDto.itemPrice = toSapCurrencyAmount(0);
                orderItemDto.itemDiscount = toSapCurrencyAmount(0);
                orderItemDto.itemDiscountedPrice = toSapCurrencyAmount(0);
                orderItemDto.itemTotal = toSapCurrencyAmount(0);
                orderItemDto.itemDiscountTotal = toSapCurrencyAmount(0);
            } else {
                // Calculate adjustment amount which is not SAP related; negative amount;
                Decimal adjustmentWithoutSapDiscount = getDiscountAmountWithoutSapDiscounts(orderItem, Schema.OrderItem.TotalAdjustmentAmount);
                // Calculate adjustment amount which is SAP related; negative amount
                Decimal sapAdjustmentamount = orderItem.TotalAdjustmentAmount - adjustmentWithoutSapDiscount;

                orderItemDto.itemPrice = toSapCurrencyAmount(orderItem.RoundedLineAmount / orderItem.Quantity);
                // Do not include SAP related adjustments - they know about it
                orderItemDto.itemDiscount = toSapCurrencyAmount(adjustmentWithoutSapDiscount / orderItem.Quantity);
                // Adjust itemDiscountedPrice not to include SAP related adjustments
                orderItemDto.itemDiscountedPrice = toSapCurrencyAmount((orderItem.TotalPrice - sapAdjustmentamount)  / orderItem.Quantity);
                orderItemDto.itemTotal = toSapCurrencyAmount(orderItem.RoundedLineAmount);
                // Adjust itemDiscountTotal not to include SAP related adjustments
                orderItemDto.itemDiscountTotal = toSapCurrencyAmount(adjustmentWithoutSapDiscount);
            }
            orderItemDto.itemDiscountReason = getDiscountReasonString(orderItem);
            orderItemDto.orderItemCategory = orderItem.TotalPrice == 0 ? 'TANN' : '';
            if (orderItemDto.orderItemCategory == 'TANN') {
                orderItemDto.itemPrice = toSapCurrencyAmount(0);
                orderItemDto.itemDiscountedPrice = toSapCurrencyAmount(0);
                orderItemDto.itemDiscount = toSapCurrencyAmount(0);
                orderItemDto.itemTotal = toSapCurrencyAmount(0);
                orderItemDto.itemDiscountTotal = toSapCurrencyAmount(0);
            }
            orderItemDto.itemSalesText = String.isBlank(orderItem.Product2.B2B_DisplayName__c) ? orderItem.Product2.Name : orderItem.Product2.B2B_DisplayName__c;
            //orderItemDto.deliveryGroupId = String.isBlank(orderItem.OrderDeliveryGroupId) ? '' : orderItem.OrderDeliveryGroupId;
            return orderItemDto;
        }

        @TestVisible
        private String formatDate(Date value) {
            return formatDate((Datetime)value);
        }

        @TestVisible
        private String formatDate(Datetime value) {
            return value?.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'') ?? '';
        }
    }

    public static String findShippingType(List<OrderItem> orderItems) {
        for (OrderItem item : orderItems) {
            if (item.Type == 'Delivery Charge') {
                return item.Product2.ProductCode;
            }
        }
        return null;
    }

    private static Decimal getDiscountAmountWithoutSapDiscounts(SObject orderOrItem, SObjectField totalAdjustmentAmountField) {
        Decimal totalAdjustmentAmount = (Decimal) orderOrItem.get(totalAdjustmentAmountField);
        for (OrderItemAdjustmentLineItem itemAdjustmentLineItem : (List<OrderItemAdjustmentLineItem>) orderOrItem.getSObjects('OrderItemAdjustmentLineItems') ?? new List<OrderItemAdjustmentLineItem>()) {
            if (SAP_PROMOTION_IDS.contains(itemAdjustmentLineItem.AdjustmentCauseId)) {
                totalAdjustmentAmount -= itemAdjustmentLineItem.Amount;
            }
        }
        return totalAdjustmentAmount;
    }


    private static String getDiscountReasonString(SObject orderOrItem) {
        Set<String> discountReason = new Set<String>();
        for (OrderItemAdjustmentLineItem itemAdjustmentLineItem : (List<OrderItemAdjustmentLineItem>) orderOrItem.getSObjects('OrderItemAdjustmentLineItems') ?? new List<OrderItemAdjustmentLineItem>()) {
            if (!SAP_PROMOTION_IDS.contains(itemAdjustmentLineItem.AdjustmentCauseId)) {
                discountReason.add(itemAdjustmentLineItem.AdjustmentCause.Name);
            }
        }
        return String.join(new List<String>(discountReason), ';');
    }

    public static String toSapCurrencyAmount(Decimal value) {
        if (value == null || value == 0) {
            return '0';
        }
        return String.valueOf(value.setScale(9, System.RoundingMode.HALF_UP));
    }

    public without sharing class SendOrdersQueueable implements Queueable, Database.AllowsCallouts {
        private Set<Id> recordIds = new Set<Id>();
        public SendOrdersQueueable(Set<Id> recordIds) {
            this.recordIds = recordIds;
        }
        public void execute(System.QueueableContext context) {
            // Fetch limits for the number of callouts that can be made in one transaction
            Integer maxCallouts = Limits.getLimitCallouts();
            Integer remainingCallouts = Limits.getCallouts();
            // Ensure we don't exceed the maximum callout limit
            Integer calloutsAvailable = Math.min(maxCallouts - remainingCallouts, this.recordIds.size());

            Set<Id> recordIdsToProcess = new Set<Id>();
            Set<Id> remainingRecordIds = new Set<Id>();

            Integer count = 0;
            // Split the recordIds into two sets: one for processing and one for the next queueable job
            for (Id recordId : this.recordIds) {
                if (count < calloutsAvailable) {
                    recordIdsToProcess.add(recordId);
                    count++;
                } else {
                    remainingRecordIds.add(recordId);
                }
            }
            // Process the records for callouts
            if (!recordIdsToProcess.isEmpty()) {
                // Callout to external service for the current batch of records
                B2B_SapOrderService.sendOrders(recordIdsToProcess);
            }
            // If there are still remaining records to process, enqueue a new queueable job
            if (!remainingRecordIds.isEmpty()) {
                // Enqueue the next job with remaining records
                B2B_SapOrderService.enqueueSendOrders(remainingRecordIds);
            }
        }
    }

    public class OrderCreationResult {
        public String id;
        public String environmnet;
        public Boolean isCreated;
        private OrderCreationResult(SapApi_SendOrder.ResponseDto response) {
            this.id = response.id;
            this.environmnet = response.sapEnvironmnet;
            this.isCreated = Boolean.valueOf(response.created ?? 'false');
        }
    }
}