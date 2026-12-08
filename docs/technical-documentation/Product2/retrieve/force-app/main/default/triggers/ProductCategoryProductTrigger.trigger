trigger ProductCategoryProductTrigger on ProductCategoryProduct (
    after insert, after update, after delete, after undelete
) {
    Set<Id> affectedProductIds = new Set<Id>();

    if (Trigger.isInsert || Trigger.isUpdate || Trigger.isUndelete) {
        for (ProductCategoryProduct pcp : Trigger.new) {
            if (pcp.ProductId != null) affectedProductIds.add(pcp.ProductId);
        }
    }

    if (Trigger.isDelete) {
        for (ProductCategoryProduct pcp : Trigger.old) {
            if (pcp.ProductId != null) affectedProductIds.add(pcp.ProductId);
        }
    }

    if (!affectedProductIds.isEmpty()) {
        System.enqueueJob(new EvaluateAndMarkProductsJob(affectedProductIds));
    }
}