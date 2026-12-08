/**
 * @description       : 
 * @author            : Manuel Ulowetz
 * @group             : 
 * @last modified on  : 11-05-2026
 * @last modified by  : Manuel Ulowetz
**/
trigger ProductMediaTrigger on ProductMedia (before insert, after insert, before update, after update, after delete) {

    new ProductMediaTriggerHandler().run();

    // Set<Id> productIds = new Set<Id>();
    // Set<Id> electronicMediaIds = new Set<Id>();
    // Set<Id> electronicMediaGroupIds = new Set<Id>();

    // if (Trigger.isInsert) {

    //     for (ProductMedia pm : Trigger.new) {
    //         if (pm.ProductId != null) {
    //             productIds.add(pm.ProductId);
    //             electronicMediaIds.add(pm.electronicMediaId);
    //             electronicMediaGroupIds.add(pm.ElectronicMediaGroupId);
    //         }
    //     }

    //     if (!productIds.isEmpty()) {
    //         Product_FallbackImageController.handleFallbackReplace(productIds,electronicMediaIds,electronicMediaGroupIds);
    //     }
    // }

    // if (Trigger.isDelete) {
    
    //     Set<Id> productIds = new Set<Id>();
    //     Map<Id, Set<Id>> productToDeletedGroups = new Map<Id, Set<Id>>();

    //     for (ProductMedia pm : Trigger.old) {
    //         if (pm.ProductId != null && pm.ElectronicMediaGroupId != null) {
    //             productIds.add(pm.ProductId);

    //             if (!productToDeletedGroups.containsKey(pm.ProductId)) {
    //                 productToDeletedGroups.put(pm.ProductId, new Set<Id>());
    //             }
    //             productToDeletedGroups.get(pm.ProductId).add(pm.ElectronicMediaGroupId);
    //         }
    //     }

    //     if (!productIds.isEmpty()) {
    //         Product_FallbackImageController.ensureFallbackMedia(productToDeletedGroups);
    //     }
    // }

}