public with sharing class B2B_ProductSubstitutionService {

    @AuraEnabled
    public static List<Product2> findSubstituteProducts(Id communityId, String productCode) {

        if (String.isBlank(productCode)) return new List<Product2>();

        ProductCatalog catalog = B2B_WebStoreCatalogRepository.findProductCatalog(
            WebStore.getSObjectType() == communityId.getSObjectType()
                ? communityId
                : B2B_Utils.resolveCommunityIdToWebstoreId(communityId)
        );
        if (catalog == null) return new List<Product2>();

        List<Product2> allProducts = [
            SELECT Id, Name, ProductCode, B2B_DisplayName__c,
                SAP_SubstituteProduct__c,
                SalesOrg__c, DistributionChannel__c,
                IsActive
            FROM Product2
            WHERE SalesOrg__c = :catalog.SalesOrg__c
            AND DistributionChannel__c = :catalog.DistributionChannel__c
        ];

        Map<Id, Product2> productById = new Map<Id, Product2>();
        Map<String, Product2> productByCode = new Map<String, Product2>();

        for (Product2 p : allProducts) {
            productById.put(p.Id, p);
            if (String.isNotBlank(p.ProductCode)) {
                productByCode.put(p.ProductCode, p);
            }
        }

        Product2 baseProduct = productByCode.get(productCode);
        if (baseProduct == null) return new List<Product2>();

        Set<Id> visited = new Set<Id>();
        Id nextId = baseProduct.SAP_SubstituteProduct__c;

        Product2 lastActiveSubstitute;
        Integer safetyCounter = 0;

        while (nextId != null && !visited.contains(nextId) && safetyCounter < 50) {
            safetyCounter++;
            visited.add(nextId);

            Product2 current = productById.get(nextId);
            if (current == null) break;

            if (current.IsActive) {
                lastActiveSubstitute = current;
            }

            nextId = current.SAP_SubstituteProduct__c;
        }

        return lastActiveSubstitute == null
            ? new List<Product2>()
            : new List<Product2>{ lastActiveSubstitute };
    }







    public static void updateSubstitutedProducts(List<Product2> products, Map<Id, Product2> oldMap) {
        Map<Id, Set<String>> codesToAdd = collectSubstitutedCodes(products);
        Map<Id, Set<String>> codesToRemove = collectCodesToRemove(products, oldMap);

        Set<Id> allSubstituteIds = new Set<Id>();
        allSubstituteIds.addAll(codesToAdd.keySet());
        allSubstituteIds.addAll(codesToRemove.keySet());

        if (allSubstituteIds.isEmpty()) {
            return;
        }

        Map<Id, Product2> substitutes = fetchSubstituteProducts(allSubstituteIds);
        List<Product2> productsToUpdate = buildProductsToUpdate(codesToAdd, codesToRemove, substitutes);
        update productsToUpdate;
    }

    private static Map<Id, Set<String>> collectSubstitutedCodes(List<Product2> products) {
        Map<Id, Set<String>> substituteIdToCodes = new Map<Id, Set<String>>();
        for (Product2 product : products) {
            Id substituteId = product.SAP_SubstituteProduct__c;
            if (substituteId == null) {
                continue;
            }
            if (!substituteIdToCodes.containsKey(substituteId)) {
                substituteIdToCodes.put(substituteId, new Set<String>());
            }
            substituteIdToCodes.get(substituteId).add(product.ProductCode?.trim());
            for (String code : product.B2B_SubstitutedProducts__c?.split(',') ?? new List<String>()) {
                substituteIdToCodes.get(substituteId).add(code?.trim());
            }
        }
        substituteIdToCodes.remove(null);
        return substituteIdToCodes;
    }

    private static Map<Id, Set<String>> collectCodesToRemove(List<Product2> products, Map<Id, Product2> oldMap) {
        Map<Id, Set<String>> substituteIdToRemoveCodes = new Map<Id, Set<String>>();
        for (Product2 product : products) {
            Product2 oldProduct = oldMap.get(product.Id);
            Id oldSubstituteId = oldProduct?.SAP_SubstituteProduct__c;
            if (oldSubstituteId != null && product.SAP_SubstituteProduct__c == null) {
                if (!substituteIdToRemoveCodes.containsKey(oldSubstituteId)) {
                    substituteIdToRemoveCodes.put(oldSubstituteId, new Set<String>());
                }
                substituteIdToRemoveCodes.get(oldSubstituteId).add(product.ProductCode?.trim());
            }
        }
        return substituteIdToRemoveCodes;
    }

    private static Map<Id, Product2> fetchSubstituteProducts(Set<Id> substituteIds) {
        if (substituteIds.isEmpty()) {
            return new Map<Id, Product2>();
        }
        return new Map<Id, Product2>([
            SELECT Id, ProductCode, B2B_SubstitutedProducts__c FROM Product2 WHERE Id IN :substituteIds
        ]);
    }

   private static List<Product2> buildProductsToUpdate(
    Map<Id, Set<String>> codesToAdd,
    Map<Id, Set<String>> codesToRemove,
    Map<Id, Product2> substitutes
) {
    List<Product2> productsToUpdate = new List<Product2>();

    Set<Id> allIds = new Set<Id>();
    allIds.addAll(codesToAdd.keySet());
    allIds.addAll(codesToRemove.keySet());

    for (Id substituteId : allIds) {
        Product2 substitutedProduct = substitutes.get(substituteId);
        if (substitutedProduct == null) {
            continue;
        }

        Set<String> updatedCodes = getExistingProductCodes(substitutedProduct);

        if (codesToRemove.containsKey(substituteId)) {
            updatedCodes.removeAll(codesToRemove.get(substituteId));
        }

        List<String> ordered = new List<String>();

        if (codesToAdd.containsKey(substituteId)) {
            for (String newCode : codesToAdd.get(substituteId)) {
                if (!String.isBlank(newCode) && !ordered.contains(newCode)) {
                    ordered.add(newCode);
                }
            }
            updatedCodes.addAll(codesToAdd.get(substituteId));
        }

        for (String existingCode : updatedCodes) {
            if (!String.isBlank(existingCode) && !ordered.contains(existingCode)) {
                ordered.add(existingCode);
            }
        }

        String updatedCodeString = String.join(ordered, ', ');

        if (substitutedProduct.B2B_SubstitutedProducts__c != updatedCodeString) {
            substitutedProduct.B2B_SubstitutedProducts__c = updatedCodeString;
            productsToUpdate.add(substitutedProduct);
        }
    }

    return productsToUpdate;
}


    private static Set<String> getExistingProductCodes(Product2 substitutedProduct) {
        Set<String> updatedCodes = new Set<String>();
        if (String.isNotBlank(substitutedProduct.B2B_SubstitutedProducts__c)) {
           String cleaned = substitutedProduct.B2B_SubstitutedProducts__c.replaceAll('\\s*,\\s*', ',');
            for (String code : cleaned.split(',')) {
                updatedCodes.add(code);
            }
        }
        return updatedCodes;
    }
}