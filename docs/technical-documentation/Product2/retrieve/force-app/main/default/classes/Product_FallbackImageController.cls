/**
 * @description       :
 * @author            : Alesia Spahiu
 * @group             :
 * @last modified on  : 09-24-2025
 * @last modified by  : Alesia Spahiu
**/
public without sharing class Product_FallbackImageController {
  

 private static Set<Id> processingProductIds = new Set<Id>();
     public static Boolean isRunning = false;


    public static void handleFallbackReplace(Set<Id> productIds, Set<Id> electronicMediaIds, Set<Id> electronicMediaGroupIds) {
        if (productIds.isEmpty()|| electronicMediaIds.isEmpty()) return;

        List<String> mediaGroups = new List<String>{ 'productDetailImage', 'productListImage' };

        Id firstProductId = new List<Id>(productIds)[0];
        Id firstelectronicMediaId = new List<Id>(electronicMediaIds)[0];
        Id firstelectronicGroupMediaId = new List<Id>(electronicMediaGroupIds)[0];

        replaceFallbackImage(firstProductId, mediaGroups, firstelectronicMediaId, firstelectronicGroupMediaId);
    }

   public static void replaceFallbackImage(
    Id productId,
    List<String> groupDeveloperNames,
    Id electronicMediaId,
    Id firstelectronicGroupMediaId
) {
    System.debug('productId ' + productId);
    System.debug('groupDeveloperNames ' + groupDeveloperNames);
    System.debug('electronicMediaId ' + electronicMediaId);

    // Query all fallback image ManagedContent Ids
    Set<Id> fallbackImageIds = new Set<Id>();
    for (ManagedContent mc : [
        SELECT Id, Name
        FROM ManagedContent
        WHERE Name LIKE 'fallbackImage%'
    ]) {
        fallbackImageIds.add(mc.Id);
    }

    // Guard conditions (using queried IDs instead of hardcoded one)
    if (productId == null || electronicMediaId == null ||
        groupDeveloperNames == null || groupDeveloperNames.isEmpty() || 
        fallbackImageIds.contains(electronicMediaId)) {
        System.debug('Guard triggered — skipping replaceFallbackImage for product ' + productId);
        return;
    }

    if (processingProductIds.contains(productId)) {
        System.debug('replaceFallbackImage: skipping recursive processing for product ' + productId);
        return;
    }
    processingProductIds.add(productId);

    try {
        Product2 prod = [
            SELECT Id, SalesOrg__c, DistributionChannel__c
            FROM Product2
            WHERE Id = :productId
            LIMIT 1
        ];

        String expectedName = String.isNotBlank(prod.SalesOrg__c)
            ? 'fallbackImage-' + prod.SalesOrg__c + '-' + prod.DistributionChannel__c
            : 'fallbackImage';

        // Query the exact ManagedContent for this product's fallback
        ManagedContent fallbackContent;
        List<ManagedContent> mcList = [
            SELECT Id, Name, AuthoredManagedContentSpace.Name
            FROM ManagedContent
            WHERE Name = :expectedName
            LIMIT 1
        ];
        if (mcList.isEmpty()) {
            System.debug('No ManagedContent found for expectedName=' + expectedName);
            return;
        }
        fallbackContent = mcList[0];

        // --- EMG map using the specific id provided ---
        Set<Id> emgIds = new Set<Id>{ firstelectronicGroupMediaId };

        Map<Id, ElectronicMediaGroup> emgMapById = new Map<Id, ElectronicMediaGroup>(
            [SELECT Id, DeveloperName
             FROM ElectronicMediaGroup
             WHERE Id IN :emgIds]
        );

        if (emgMapById.isEmpty()) {
            throw new AuraHandledException('No media groups found for: ' + String.join(groupDeveloperNames, ','));
        }

        List<ProductMedia> toDelete = new List<ProductMedia>();
        List<ProductMedia> toInsert = new List<ProductMedia>();

        for (ElectronicMediaGroup emg : emgMapById.values()) {
            List<ProductMedia> oldFallback = [
                SELECT Id
                FROM ProductMedia
                WHERE ProductId = :productId
                  AND ElectronicMediaId = :fallbackContent.Id
                  AND ElectronicMediaGroupId = :emg.Id
            ];
            if (!oldFallback.isEmpty()) {
                toDelete.addAll(oldFallback);
                System.debug('Will delete ' + oldFallback.size() + ' old fallback ProductMedia records for emg ' + emg.Id);
            }
            Integer sameMediaCount = [
                SELECT COUNT()
                FROM ProductMedia
                WHERE ProductId = :productId
                  AND ElectronicMediaGroupId = :emg.Id
                  AND ElectronicMediaId = :electronicMediaId
            ];
            if (sameMediaCount > 0) {
                System.debug('Real ProductMedia already exists for product ' + productId + ' emg ' + emg.Id + ' electronicMediaId ' + electronicMediaId + '. Skipping insert.');
                continue;
            }

            Integer nonFallbackCount = [
                SELECT COUNT()
                FROM ProductMedia
                WHERE ProductId = :productId
                  AND ElectronicMediaGroupId = :emg.Id
                  AND ElectronicMediaId != :fallbackContent.Id
            ];
            if (nonFallbackCount > 0) {
                System.debug('There is already a non-fallback media in group ' + emg.Id + ' for product ' + productId + '. Skipping insert.');
                continue;
            }

            ProductMedia pm = new ProductMedia();
            pm.ProductId = productId;
            pm.ElectronicMediaId = electronicMediaId;
            pm.ElectronicMediaGroupId = emg.Id;
            toInsert.add(pm);
            System.debug('Prepared insert ProductMedia for product ' + productId + ', emg ' + emg.Id + ', emId ' + electronicMediaId);
        }

        if (!toDelete.isEmpty()) {
            try {
                delete toDelete;
            } catch (DmlException d1) {
                System.debug('Error deleting fallback ProductMedia: ' + d1.getMessage());
            }
        }

        if (!toInsert.isEmpty()) {
            try {
                insert toInsert;
            } catch (DmlException d2) {
                System.debug('Error inserting ProductMedia: ' + d2.getMessage());
            }
        }

    } finally {
        processingProductIds.remove(productId);
    }
}



public static void evaluateAndMarkProducts(Set<Id> productIds) {
        System.debug('EVAL: productIds=' + productIds);

    if (productIds ==null || productIds.isEmpty()) return;

    System.debug('EVAL: productIds=' + productIds);

    Set<Id> productsWithMatchingCategory = new Set<Id>();
    for (ProductCategoryProduct pcp : [
        SELECT ProductId
        FROM ProductCategoryProduct
        WHERE ProductId IN :productIds
    ]) {
        if (pcp.ProductId != null) {
            productsWithMatchingCategory.add(pcp.ProductId);
        }
    }
    System.debug('EVAL: productsWithMatchingCategory=' + productsWithMatchingCategory);

    Set<Id> productsWithEntitlement = new Set<Id>();
    for (CommerceEntitlementProduct ep : [
        SELECT ProductId
        FROM CommerceEntitlementProduct
        WHERE ProductId IN :productIds
    ]) {
        if (ep.ProductId != null) {
            productsWithEntitlement.add(ep.ProductId);
        }
    }
    System.debug('EVAL: productsWithEntitlement=' + productsWithEntitlement);

    List<Product2> prodsToUpdate = new List<Product2>();
    for (Product2 p : [
        SELECT Id, Is_Sent_On_The_Shop__c, SalesOrg__c, DistributionChannel__c
        FROM Product2
        WHERE Id IN :productIds
    ]) {
        Boolean hasCategory = productsWithMatchingCategory.contains(p.Id);
        Boolean hasEnt = productsWithEntitlement.contains(p.Id);

        Boolean shouldBeSent = false;

        if (p.SalesOrg__c == '0321' && p.DistributionChannel__c == '01') {
            shouldBeSent = (hasCategory && hasEnt);
            System.debug('shouldBeSent '+ shouldBeSent);

        } else if ((p.SalesOrg__c == '0067' && p.DistributionChannel__c == '01')){
            shouldBeSent = true;
            System.debug('shouldBeSent '+ shouldBeSent);

        }
        else if ((p.SalesOrg__c == '0500' && p.DistributionChannel__c == '01')){
            shouldBeSent = true;
            System.debug('shouldBeSent '+ shouldBeSent);

        }

        System.debug('EVAL: Product ' + p.Id + 
                     ' salesOrg=' + p.SalesOrg__c + 
                     ' distChannel=' + p.DistributionChannel__c + 
                     ' hasCategory=' + hasCategory + 
                     ' hasEnt=' + hasEnt + 
                     ' shouldBeSent=' + shouldBeSent);

        if (p.Is_Sent_On_The_Shop__c != shouldBeSent) {
            prodsToUpdate.add(new Product2(
                Id = p.Id,
                Is_Sent_On_The_Shop__c = shouldBeSent
            ));
        }
    }

    if (!prodsToUpdate.isEmpty()) {
        update prodsToUpdate;
    }
}


@testVisible
private static final List<String> MEDIA_GROUP_DEVELOPER_NAMES = 
new List<String>{ 'productDetailImage', 'productListImage' };


/**
     * Determines which products should get fallback media created,
     * based on Is_Sent_On_The_Shop__c.
     * @param newRecords The new product records from Trigger.new
     * @param oldMap The old map from Trigger.oldMap (null if insert)
     * @param isInsert Whether this was called from insert
     */
    public static void handleShopFlagTransition(List<Product2> newRecords, Map<Id, Product2> oldMap, Boolean isInsert) {
        Set<Id> toProcess = new Set<Id>();

        for (Product2 pNew : newRecords) {
            Boolean newVal = (pNew.Is_Sent_On_The_Shop__c == true);

            if (isInsert && newVal) {
                toProcess.add(pNew.Id);
            }
            else if (!isInsert && oldMap != null) {
                Product2 pOld = oldMap.get(pNew.Id);
                Boolean oldVal = (pOld != null && pOld.Is_Sent_On_The_Shop__c == true);

                if (!oldVal && newVal) {
                    toProcess.add(pNew.Id);
                }
            }
        }

        if (!toProcess.isEmpty()) {
            createProductMediaFromElectronicId(toProcess);
        }
    }


public static void createProductMediaFromElectronicId(Set<Id> productIds) {
    System.debug('>>> Entering createProductMediaFromElectronicId, productIds = ' + productIds);

    if (productIds == null || productIds.isEmpty()) return;

    // --- Step 1: Query products and SalesOrg ---
    Map<Id, Product2> products = new Map<Id, Product2>([
        SELECT Id, Name, SalesOrg__c,DistributionChannel__c
        FROM Product2
        WHERE Id IN :productIds
    ]);
    System.debug('>>> Queried products size = ' + products.size());
    if (products.isEmpty()) return;

    Set<String> fallbackNames = new Set<String>();
    Map<Id, String> productToFallbackName = new Map<Id, String>();
    String queryPart = '';
    for (Product2 p : products.values()) {
        String fallbackName = String.isNotBlank(p.SalesOrg__c) 
                              ? 'fallbackImage-' + p.SalesOrg__c +'-'+p.DistributionChannel__c
                              : 'fallbackImage';
        fallbackNames.add(fallbackName);
        productToFallbackName.put(p.Id, fallbackName);
        queryPart  ='%'+p.SalesOrg__c+'%';
    }

   

    Map<String, ManagedContent> nameToContent = new Map<String, ManagedContent>();
    for (ManagedContent mc : [
        SELECT Id, Name, AuthoredManagedContentSpace.Name
        FROM ManagedContent where Name LIKE 'fallbackImage%' AND  Name LIKE :queryPart
    ]) {
        nameToContent.put(mc.Name, mc);
        }
    

    Map<String, Set<Id>> existingByGroup = new Map<String, Set<Id>>();
    List<ProductMedia> existingPMs = [
        SELECT Id, ProductId, ElectronicMediaGroup.DeveloperName
        FROM ProductMedia
        WHERE ProductId IN :productIds
    ];
    for (ProductMedia pm : existingPMs) {
        String key = pm.ElectronicMediaGroup.DeveloperName;
        if (!existingByGroup.containsKey(key)) existingByGroup.put(key, new Set<Id>());
        existingByGroup.get(key).add(pm.ProductId);
    }

    Map<String, Id> mediaGroupIds = new Map<String, Id>();
    for (ElectronicMediaGroup emg : [
        SELECT Id, DeveloperName
        FROM ElectronicMediaGroup
        WHERE DeveloperName IN :MEDIA_GROUP_DEVELOPER_NAMES
    ]) {
        mediaGroupIds.put(emg.DeveloperName, emg.Id);
    }

    List<ProductMedia> toInsert = new List<ProductMedia>();
    for (Product2 p : products.values()) {
        String fallbackName = productToFallbackName.get(p.Id);
        ManagedContent fallbackContent = nameToContent.get(fallbackName);
        if (fallbackContent == null) {
            System.debug('>>> No fallback ManagedContent for product ' + p.Id + ', expected name = ' + fallbackName);
            continue;
        }

        for (String groupDevName : MEDIA_GROUP_DEVELOPER_NAMES) {
            if (!mediaGroupIds.containsKey(groupDevName)) continue;
            if (existingByGroup.containsKey(groupDevName) && existingByGroup.get(groupDevName).contains(p.Id)) continue;

            ProductMedia pm = new ProductMedia();
            pm.ProductId = p.Id;
            pm.ElectronicMediaId = fallbackContent.Id;
            pm.ElectronicMediaGroupId = mediaGroupIds.get(groupDevName);
            toInsert.add(pm);

            System.debug('>>> Adding ProductMedia for product ' + p.Id + ', group ' + groupDevName + ', EMId = ' + fallbackContent.Id);
        }
    }

    if (!toInsert.isEmpty()) {
        try {
            insert toInsert;
            System.debug('>>> Inserted ProductMedia successfully, count = ' + toInsert.size());
        } catch (DmlException dmx) {
            System.debug('!!! DML Error inserting ProductMedia: ' + dmx.getMessage());
            System.debug('! Records attempted: ' + toInsert);
        }
    } else {
        System.debug('>>> Nothing to insert, exiting.');
    }
}


public static void ensureFallbackMedia(Map<Id, Set<Id>> productToDeletedGroups) {
    if (productToDeletedGroups == null || productToDeletedGroups.isEmpty()) return;

    Map<Id, Product2> products = new Map<Id, Product2>([
        SELECT Id, SalesOrg__c,DistributionChannel__c
        FROM Product2
        WHERE Id IN :productToDeletedGroups.keySet()
    ]);

    if (products.isEmpty()) return;

    Set<String> fallbackNames = new Set<String>();
    Map<Id, String> productToFallbackName = new Map<Id, String>();
    String queryPart ='' ;
    for (Product2 p : products.values()) {
        String fallbackName = String.isNotBlank(p.SalesOrg__c) 
                              ? 'fallbackImage-' + p.SalesOrg__c +'-'+p.DistributionChannel__c
                              : 'fallbackImage';
        fallbackNames.add(fallbackName);
        productToFallbackName.put(p.Id, fallbackName);
        queryPart='%'+p.SalesOrg__c+'%';
    }

    Map<String, ManagedContent> nameToContent = new Map<String, ManagedContent>();
    for (ManagedContent mc : [
        SELECT Id, Name
       FROM ManagedContent where Name LIKE 'fallbackImage%' AND Name LIKE :queryPart
    ]) {

        nameToContent.put(mc.Name, mc);
    }
    Map<Id, Map<Id, Integer>> productGroupCounts = new Map<Id, Map<Id, Integer>>();
    for (AggregateResult ar : [
        SELECT ProductId pId, ElectronicMediaGroupId gId, COUNT(Id) cnt
        FROM ProductMedia
        WHERE ProductId IN :productToDeletedGroups.keySet()
        GROUP BY ProductId, ElectronicMediaGroupId
    ]) {
        Id pid = (Id)ar.get('pId');
        Id gid = (Id)ar.get('gId');
        Integer cnt = (Integer)ar.get('cnt');

        if (!productGroupCounts.containsKey(pid)) {
            productGroupCounts.put(pid, new Map<Id, Integer>());
        }
        productGroupCounts.get(pid).put(gid, cnt);
    }

    List<ProductMedia> toInsert = new List<ProductMedia>();
    for (Id pid : productToDeletedGroups.keySet()) {
        String fallbackName = productToFallbackName.get(pid);
        ManagedContent fallbackContent = nameToContent.get(fallbackName);
        if (fallbackContent == null) {
            System.debug('No fallback ManagedContent found for product ' + pid + ', expected name: ' + fallbackName);
            continue;
        }

        for (Id gid : productToDeletedGroups.get(pid)) {
            Boolean groupHasMedia = productGroupCounts.containsKey(pid) &&
                                    productGroupCounts.get(pid).containsKey(gid) &&
                                    productGroupCounts.get(pid).get(gid) > 0;

            if (!groupHasMedia) {
                ProductMedia pm = new ProductMedia();
                pm.ProductId = pid;
                pm.ElectronicMediaId = fallbackContent.Id;
                pm.ElectronicMediaGroupId = gid;
                toInsert.add(pm);

            }
        }
    }

    if (!toInsert.isEmpty()) {
        try {
            insert toInsert;
            System.debug('Inserted ' + toInsert.size() + ' fallback ProductMedia records.');
        } catch (DmlException dmx) {
            System.debug('Error inserting fallback ProductMedia: ' + dmx.getMessage());
        }
    }
}



}