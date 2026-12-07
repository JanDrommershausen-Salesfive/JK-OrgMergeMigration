/**
 * Sends the order to SAP like SapApi_SendOrder (same endpoint, timeout, request envelope, key renames, response type), but adds
 * "itemShippingTotal" (= the final price itemTotal) to the items whose itemId is in serviceItemIds; all other items get itemShippingTotal "0" (SAP expects the attribute on every item).
 * "priceChangeAllowed" is not sent at all.
 * Why an own class: SapApi_SendOrder.OrderItemDto has no such field, is not virtual (cannot be extended) and is not ours to change.
 * The field is added to the serialized JSON in formatRequestJson. SapApi_* classes are used as they are, not modified.
 */
public inherited sharing class QuoteSapOrderSender extends SapApi.Post {

    private static final String NO_SHIPPING_TOTAL = '0';

    private final Set<String> serviceItemIds;

    public QuoteSapOrderSender(Set<String> serviceItemIds) {
        this.serviceItemIds = serviceItemIds ?? new Set<String>();
        this.setRequestRemoveNullValues(true);
    }

    public SapApi_SendOrder.ResponseDto send(SapApi_SendOrder.OrderDto order) {
        return (SapApi_SendOrder.ResponseDto) this.sendHttpRequest(new RequestDto(order));
    }

    protected override String getClassName() {
        return QuoteSapOrderSender.class.getName();
    }

    @TestVisible
    protected override String getEndpoint() {
        return super.getEndpoint() + '/http/sf/salesorder';
    }

    protected override Integer getTimeoutInMilliseconds() {
        return 60 * 1000;
    }

    protected override Type getResponseType() {
        return SapApi_SendOrder.ResponseDto.class;
    }

    /** sets itemShippingTotal on every item (Service: itemTotal, others: 0), then applies the same key renames as SapApi_SendOrder */
    @TestVisible
    protected override String formatRequestJson(String requestJson) {
        return withPriceChangeAllowed(requestJson)
            .replace('salesOrg_c', 'salesOrg__c')
            .replace('distributionChannel_c', 'distributionChannel__c')
            .replace('division_c', 'division__c')
            .replace('productId_c', 'productId__c');
    }

    private String withPriceChangeAllowed(String requestJson) {
        Map<String, Object> root = (Map<String, Object>) JSON.deserializeUntyped(requestJson);
        Map<String, Object> order = (Map<String, Object>) root.get('order');
        List<Object> items = order == null ? null : (List<Object>) order.get('items');
        if (items != null) {
            for (Object o : items) {
                Map<String, Object> item = (Map<String, Object>) o;
                // SAP's mapping expects itemShippingTotal on EVERY item: a missing one shifts its value queue and fails the whole order
                // ("Cannot produce target element .../SalesOrderCondition[2]/Value"), so non-service items send 0
                if (serviceItemIds.contains(String.valueOf(item.get('itemId')))) {
                    item.put('itemShippingTotal', item.get('itemTotal'));
                } else {
                    item.put('itemShippingTotal', NO_SHIPPING_TOTAL);
                }
            }
        }
        return JSON.serialize(root);
    }

    private class RequestDto {
        private String Environment;
        private SapApi_SendOrder.OrderDto order;

        private RequestDto(SapApi_SendOrder.OrderDto order) {
            this.Environment = SapConfig.getInstance().getEnvironment();
            this.order = order;
        }
    }
}