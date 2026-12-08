trigger EntitlementProductTrigger on CommerceEntitlementProduct	 (
    after insert, after update, after delete, after undelete
) {
    Set<Id> affectedProductIds = new Set<Id>();

    if (Trigger.isInsert || Trigger.isUpdate || Trigger.isUndelete) {
        for (CommerceEntitlementProduct	 ep : Trigger.new) {
            if (ep.ProductId != null) affectedProductIds.add(ep.ProductId);
        }
    }

    if (Trigger.isDelete) {
        for (CommerceEntitlementProduct	 ep : Trigger.old) {
            if (ep.ProductId != null) affectedProductIds.add(ep.ProductId);
        }
    }

    if (!affectedProductIds.isEmpty()) {
        Product_FallbackImageController.evaluateAndMarkProducts(affectedProductIds);
    }
}