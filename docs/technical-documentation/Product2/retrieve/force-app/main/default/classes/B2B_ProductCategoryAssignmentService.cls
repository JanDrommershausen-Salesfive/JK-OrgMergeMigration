public inherited sharing class B2B_ProductCategoryAssignmentService {

    public static final String DEFAULT_CATEGORY = 'OO';

    @TestVisible
    private static final Map<String, String> PRODUCT_FIELD_TO_B2B_FIELD_NAME = new Map<String, String>{
       
        'B2B_Sparepart_Product_Category__c' => 'Sparepart Product Category',
        'B2B_Sparepart_Product_Category_US__c' => 'Sparepart Product Category US',
        'B2B_Accessories_Product_Category__c' => 'Accessories Product Category',
        'B2B_Marketing_Materials_Product_Category__c' => 'Marketing Materials Product Category',
        'B2B_Lamp_Brand__c' => 'Lamp Brand'
    };

    @TestVisible
    private static final Set<String> US_SHARED_UNASSIGNED_FIELDS = new Set<String>{
        'B2B_Sparepart_Product_Category_US__c',
        'B2B_Accessories_Product_Category__c',
        'B2B_Marketing_Materials_Product_Category__c',
        'B2B_Lamp_Brand__c'
    };

    @TestVisible
    private static final String US_SHARED_UNASSIGNED_SOURCE_FIELD = 'B2B_Sparepart_Product_Category_US__c';

    @TestVisible
    private static DefaultCategoryChecker defaultCategoryChecker {
        get {
            if (defaultCategoryChecker == null) {
                defaultCategoryChecker = new DefaultCategoryChecker();
            }
            return defaultCategoryChecker;
        }
        set;
    }

    private static Map<String, Set<String>> activeSparepartProductCategories = initActiveSparepartProductCategories();

    private class CategoryState {
        Boolean hasActiveNonDefault = false;
        Boolean hasInactive = false;
    }

    private class SharedGroupState {
        Boolean hasAnyActiveNonDefault = false;
        Boolean hasAnyInactive = false;
    }

    @TestVisible
    private static Boolean isSharedUsUnassignedField(String fieldApiName) {
        return US_SHARED_UNASSIGNED_FIELDS.contains(fieldApiName);
    }

    private static Boolean shouldRun(Map<Id, Product2> oldMap, List<Product2> newList) {
        Boolean isInsert = (oldMap == null || oldMap.isEmpty());
        if (isInsert) return true;

        for (Product2 pNew : newList) {
            Product2 pOld = oldMap.get(pNew.Id);
            if (pOld == null) return true;

            for (String fieldName : PRODUCT_FIELD_TO_B2B_FIELD_NAME.keySet()) {
                String oldVal = (String) pOld.get(fieldName);
                String newVal = (String) pNew.get(fieldName);

                if (oldVal != newVal) {
                    return true;
                }
            }
        }
        return false;
    }

    public static void assignDefaultCategoryIfNeeded(List<Product2> products) {
        assignDefaultCategoryIfNeeded(products, new Map<Id, Product2>());
    }

    public static void assignDefaultCategoryIfNeeded(List<Product2> products, Map<Id, Product2> oldMap) {
        System.debug('================= ENTER assignDefaultCategoryIfNeeded =================');

        Boolean should = shouldRun(oldMap, products);
        System.debug('shouldRun = ' + should);

        if (!should) {
            System.debug('SKIP assignDefaultCategoryIfNeeded – no category fields changed.');
            return;
        }

        for (Product2 product : products) {
            System.debug('---- PRODUCT: ' + product.Id + ' ----');

            if (product.IsShippingProduct__c) {
                System.debug('Skipping shipping product.');
                continue;
            }

            for (String fieldApiName : PRODUCT_FIELD_TO_B2B_FIELD_NAME.keySet()) {
                System.debug('>> FIELD: ' + fieldApiName);

                String fieldValue = (String) product.get(fieldApiName);
                Set<String> picklistValues = parseCategoryMultiPicklist(fieldValue);

                Set<String> activeValues = new Set<String>();
                Set<String> inactiveValues = new Set<String>();

                for (String val : picklistValues) {
                    if (String.isBlank(val) || val == DEFAULT_CATEGORY) {
                        continue;
                    }

                    if (isPicklistValueValid(Product2.sObjectType, fieldApiName, val)) {
                        activeValues.add(val);
                    } else {
                        inactiveValues.add(val);
                    }
                }

                Set<String> finalValues = new Set<String>();
                finalValues.addAll(activeValues);
                finalValues.addAll(inactiveValues);

                // FIELD TEXT RULE ONLY
                if (!activeValues.isEmpty()) {
                    System.debug('Field has active non-default value(s) -> removing DEFAULT_CATEGORY from field ' + fieldApiName);
                    finalValues.remove(DEFAULT_CATEGORY);
                } else {
                    System.debug('Field has no active non-default value(s) -> adding DEFAULT_CATEGORY to field ' + fieldApiName);
                    finalValues.add(DEFAULT_CATEGORY);
                }

                String finalValueString = String.join(new List<String>(finalValues), ';');
                System.debug('Setting field ' + fieldApiName + ' to: ' + finalValueString);
                product.put(fieldApiName, finalValueString);
            }
        }

        System.debug('================= EXIT assignDefaultCategoryIfNeeded =================');
    }

    public static void manageCategoryAssignments(List<Product2> products) {
        manageCategoryAssignments(products, new Map<Id, Product2>());
    }

    public static void manageCategoryAssignments(List<Product2> products, Map<Id, Product2> oldMap) {
        System.debug('================= ENTER manageCategoryAssignments =================');

        Boolean should = shouldRun(oldMap, products);
        System.debug('shouldRun = ' + should);

        if (!should) {
            System.debug('SKIP manageCategoryAssignments – no category fields changed.');
            return;
        }

        if (products == null || products.isEmpty()) {
            System.debug('No products to process.');
            return;
        }

        DataRepository repository = new DataRepository(products, oldMap);

        List<ProductCategoryProduct> toInsert = new List<ProductCategoryProduct>();
        List<ProductCategoryProduct> toDelete = new List<ProductCategoryProduct>();

        for (Product2 product : products) {
            System.debug('---- PRODUCT: ' + product.Id + ' ----');

            Id catalogId = repository.getCatalogId(product.Id);
            System.debug('CatalogId = ' + catalogId);

            if (catalogId == null) {
                System.debug('No catalog found — skipping product.');
                continue;
            }

            SharedGroupState sharedState = getSharedUsGroupState(repository, product.Id);
            Boolean sharedGroupNeedsDefault = sharedState.hasAnyInactive || !sharedState.hasAnyActiveNonDefault;

            System.debug(
                'Shared group state -> hasAnyActiveNonDefault = ' + sharedState.hasAnyActiveNonDefault +
                ' | hasAnyInactive = ' + sharedState.hasAnyInactive +
                ' | sharedGroupNeedsDefault = ' + sharedGroupNeedsDefault
            );

            for (String fieldApiName : PRODUCT_FIELD_TO_B2B_FIELD_NAME.keySet()) {
                System.debug('>> FIELD: ' + fieldApiName);

                Set<String> newKeys = repository.getNewCategoryKeys(product.Id, fieldApiName);
                Set<String> oldKeys = repository.getOldCategoryKeys(product.Id, fieldApiName);

                System.debug('NewKeys = ' + newKeys);
                System.debug('OldKeys = ' + oldKeys);

                AssignmentDelta delta = calculateAssignmentDelta(newKeys, oldKeys);

                System.debug('Delta.toAdd = ' + delta.toAdd);
                System.debug('Delta.toRemove = ' + delta.toRemove);

                CategoryState fieldState = getCategoryState(newKeys, fieldApiName);
                Boolean fieldHasActiveValues = fieldState.hasActiveNonDefault;
                Boolean fieldNeedsDefault = !fieldHasActiveValues || fieldState.hasInactive;

                System.debug(
                    'Per-field flags - fieldHasActiveValues = ' + fieldHasActiveValues +
                    ' | fieldHasInactiveValues = ' + fieldState.hasInactive +
                    ' | fieldNeedsDefault = ' + fieldNeedsDefault
                );

                // NORMAL ADD LOOP FOR NON-DEFAULT CATEGORIES ONLY
                for (String categoryKey : (delta.toAdd == null ? new Set<String>() : delta.toAdd)) {
                    System.debug('Trying to ADD categoryKey: ' + categoryKey);

                    if (categoryKey == DEFAULT_CATEGORY) {
                        System.debug('Skipping DEFAULT_CATEGORY in delta add loop - handled by enforcement logic');
                        continue;
                    }

                    Id categoryId = repository.getCatalogCategory(catalogId, categoryKey, fieldApiName);
                    Boolean alreadyAssigned = repository.isProductAssignedToCategory(categoryId, product.Id);

                    if (categoryId != null && !alreadyAssigned) {
                        ProductCategoryProduct candidate = new ProductCategoryProduct(
                            ProductId = product.Id,
                            ProductCategoryId = categoryId
                        );
                        if (!containsPcpInsert(toInsert, candidate.ProductId, candidate.ProductCategoryId)) {
                            toInsert.add(candidate);
                        }
                    } else {
                        System.debug('SKIPPING insert — categoryId null OR already assigned');
                    }
                }

                // NORMAL REMOVE LOOP FOR NON-DEFAULT CATEGORIES ONLY
                for (String categoryKey : (delta.toRemove == null ? new Set<String>() : delta.toRemove)) {
                    System.debug('Trying to REMOVE categoryKey: ' + categoryKey);

                    if (categoryKey == DEFAULT_CATEGORY) {
                        System.debug('Skipping DEFAULT_CATEGORY in delta remove loop - handled by enforcement logic');
                        continue;
                    }

                    Id categoryId = repository.getCatalogCategory(catalogId, categoryKey, fieldApiName);
                    System.debug('Resolved categoryId for delete = ' + categoryId);

                    Id pcpId = repository.getProductCategoryProductId(categoryId, product.Id);
                    System.debug('Lookup: categoryId = ' + categoryId + ' | pcpId = ' + pcpId);

                    if (pcpId != null) {
                        ProductCategoryProduct candidate = new ProductCategoryProduct(Id = pcpId);
                        if (!containsPcpDelete(toDelete, candidate.Id)) {
                            toDelete.add(candidate);
                        }
                    } else {
                        System.debug('SKIPPING delete — no existing PCP');
                    }
                }

                // DEFAULT_CATEGORY ENFORCEMENT
                Id fieldDefaultCategoryId = repository.getCatalogCategory(catalogId, DEFAULT_CATEGORY, fieldApiName);
                Id sharedUsDefaultCategoryId = repository.getSharedUsDefaultCategoryId(catalogId);

                if (isSharedUsUnassignedField(fieldApiName)) {
                    Id enforcedDefaultCategoryId = sharedUsDefaultCategoryId;
                    Boolean defaultAlreadyAssigned = repository.isProductAssignedToCategory(enforcedDefaultCategoryId, product.Id);

                    if (sharedGroupNeedsDefault && !defaultAlreadyAssigned) {
                        System.debug('ENFORCE INSERT shared US Unassigned for field ' + fieldApiName);

                        ProductCategoryProduct candidate = new ProductCategoryProduct(
                            ProductId = product.Id,
                            ProductCategoryId = enforcedDefaultCategoryId
                        );
                        if (enforcedDefaultCategoryId != null
                            && !containsPcpInsert(toInsert, candidate.ProductId, candidate.ProductCategoryId)) {
                            toInsert.add(candidate);
                        }
                    }

                    if (!sharedGroupNeedsDefault && defaultAlreadyAssigned) {
                        System.debug('ENFORCE DELETE shared US Unassigned for field ' + fieldApiName);

                        Id pcpId = repository.getProductCategoryProductId(enforcedDefaultCategoryId, product.Id);
                        if (pcpId != null && !containsPcpDelete(toDelete, pcpId)) {
                            toDelete.add(new ProductCategoryProduct(Id = pcpId));
                        }
                    }
                } else {
                    Boolean defaultAlreadyAssigned = repository.isProductAssignedToCategory(fieldDefaultCategoryId, product.Id);

                    if (fieldNeedsDefault && !defaultAlreadyAssigned) {
                        System.debug('ENFORCE INSERT field Unassigned for ' + fieldApiName);

                        ProductCategoryProduct candidate = new ProductCategoryProduct(
                            ProductId = product.Id,
                            ProductCategoryId = fieldDefaultCategoryId
                        );
                        if (fieldDefaultCategoryId != null
                            && !containsPcpInsert(toInsert, candidate.ProductId, candidate.ProductCategoryId)) {
                            toInsert.add(candidate);
                        }
                    }

                    if (!fieldNeedsDefault && defaultAlreadyAssigned) {
                        System.debug('ENFORCE DELETE field Unassigned for ' + fieldApiName);

                        Id pcpId = repository.getProductCategoryProductId(fieldDefaultCategoryId, product.Id);
                        if (pcpId != null && !containsPcpDelete(toDelete, pcpId)) {
                            toDelete.add(new ProductCategoryProduct(Id = pcpId));
                        }
                    }
                }
            }
        }

        System.debug('Final toDelete count = ' + toDelete.size());
        System.debug('Final toInsert count = ' + toInsert.size());

        if (!toDelete.isEmpty()) {
            System.debug('DELETING: ' + JSON.serialize(toDelete));
            delete toDelete;
        }

        if (!toInsert.isEmpty()) {
            System.debug('INSERTING: ' + JSON.serialize(toInsert));
            insert toInsert;
        }

        System.debug('================= EXIT manageCategoryAssignments =================');
    }

    private static Boolean containsPcpInsert(List<ProductCategoryProduct> records, Id productId, Id categoryId) {
        for (ProductCategoryProduct rec : records) {
            if (rec.ProductId == productId && rec.ProductCategoryId == categoryId) {
                return true;
            }
        }
        return false;
    }

    private static Boolean containsPcpDelete(List<ProductCategoryProduct> records, Id pcpId) {
        for (ProductCategoryProduct rec : records) {
            if (rec.Id == pcpId) {
                return true;
            }
        }
        return false;
    }

    private static Boolean isPicklistValueValid(SObjectType sobjType, String fieldApiName, String value) {
        if (String.isBlank(value)) return true;

        Set<String> activeValues = getActivePicklistValues(sobjType, fieldApiName);
        return activeValues.contains(value);
    }

    private static Set<String> getActivePicklistValues(SObjectType sobjType, String fieldApiName) {
        Set<String> activeValues = new Set<String>();

        Schema.DescribeFieldResult dfr =
            sobjType.getDescribe().fields.getMap().get(fieldApiName).getDescribe();

        for (Schema.PicklistEntry entry : dfr.getPicklistValues()) {
            if (entry.isActive()) {
                activeValues.add(entry.getValue());
            }
        }
        return activeValues;
    }

    private static CategoryState getCategoryState(Set<String> keys, String fieldApiName) {
        CategoryState state = new CategoryState();

        for (String keyVal : (keys == null ? new Set<String>() : keys)) {
            if (String.isBlank(keyVal) || keyVal == DEFAULT_CATEGORY) {
                continue;
            }

            if (isPicklistValueValid(Product2.sObjectType, fieldApiName, keyVal)) {
                state.hasActiveNonDefault = true;
            } else {
                state.hasInactive = true;
            }
        }

        return state;
    }

    private static SharedGroupState getSharedUsGroupState(Product2 product) {
        SharedGroupState state = new SharedGroupState();

        for (String sharedField : US_SHARED_UNASSIGNED_FIELDS) {
            Set<String> keys = parseCategoryMultiPicklist((String) product.get(sharedField));
            CategoryState fieldState = getCategoryState(keys, sharedField);

            if (fieldState.hasActiveNonDefault) {
                state.hasAnyActiveNonDefault = true;
            }
            if (fieldState.hasInactive) {
                state.hasAnyInactive = true;
            }
        }

        return state;
    }

    private static SharedGroupState getSharedUsGroupState(DataRepository repository, Id productId) {
        SharedGroupState state = new SharedGroupState();

        for (String sharedField : US_SHARED_UNASSIGNED_FIELDS) {
            Set<String> keys = repository.getNewCategoryKeys(productId, sharedField);
            CategoryState fieldState = getCategoryState(keys, sharedField);

            if (fieldState.hasActiveNonDefault) {
                state.hasAnyActiveNonDefault = true;
            }
            if (fieldState.hasInactive) {
                state.hasAnyInactive = true;
            }
        }

        return state;
    }

    public inherited sharing class DataRepository {
        private Set<String> salesOrgs = new Set<String>();
        private Set<String> distributionChannels = new Set<String>();
        private Set<String> allCategoryKeys = new Set<String>{ DEFAULT_CATEGORY };

        private Map<Id, Map<String, Set<String>>> productToCurrentCategoriesByField = new Map<Id, Map<String, Set<String>>>();
        private Map<Id, Map<String, Set<String>>> productToOldCategoriesByField = new Map<Id, Map<String, Set<String>>>();

        private Map<Id, String> productToOrgChannelKey = new Map<Id, String>();
        private Map<String, Id> orgChannelKeyToCatalogId;
        private Map<Id, Map<String, Map<String, Id>>> catalogIdToFieldToCategoryKeyToId;
        private Map<String, ProductCategoryProduct> assignmentMap;

        public DataRepository(List<Product2> products, Map<Id, Product2> oldMap) {
            collectData(products, oldMap);
        }

        private void collectData(List<Product2> products, Map<Id, Product2> oldMap) {
            for (Product2 product : products) {
                salesOrgs.add(product.SalesOrg__c);
                distributionChannels.add(product.DistributionChannel__c);

                Map<String, Set<String>> currentFieldMap = new Map<String, Set<String>>();
                Map<String, Set<String>> oldFieldMap = new Map<String, Set<String>>();

                for (String fieldApiName : PRODUCT_FIELD_TO_B2B_FIELD_NAME.keySet()) {
                    String fieldValue = (String) product.get(fieldApiName);
                    Set<String> currentCategories = parseCategoryMultiPicklist(fieldValue);
                    currentFieldMap.put(fieldApiName, currentCategories);
                    allCategoryKeys.addAll(currentCategories);

                    Product2 oldProduct = oldMap?.get(product.Id);
                    String oldFieldValue = (String) oldProduct?.get(fieldApiName);
                    Set<String> oldCategories = parseCategoryMultiPicklist(oldFieldValue);
                    oldFieldMap.put(fieldApiName, oldCategories);
                    allCategoryKeys.addAll(oldCategories);
                }

                productToCurrentCategoriesByField.put(product.Id, currentFieldMap);
                productToOldCategoriesByField.put(product.Id, oldFieldMap);

                String orgChannelKey = product.SalesOrg__c + '-' + product.DistributionChannel__c;
                productToOrgChannelKey.put(product.Id, orgChannelKey);
            }

            findCatalogsAndCategories();
            findExistingAssignments();
        }

        private void findCatalogsAndCategories() {
            this.orgChannelKeyToCatalogId = fetchProductCatalogsByOrgChannelKey(salesOrgs, distributionChannels);
            this.catalogIdToFieldToCategoryKeyToId = new Map<Id, Map<String, Map<String, Id>>>();

            Set<Id> catalogIds = new Set<Id>(orgChannelKeyToCatalogId.values());

            for (String fieldApiName : PRODUCT_FIELD_TO_B2B_FIELD_NAME.keySet()) {
                Map<Id, Map<String, Id>> fieldMap = fetchCategoryKeyToIdMapByCatalog(
                    catalogIds,
                    allCategoryKeys,
                    fieldApiName
                );

                for (Id catalogId : fieldMap.keySet()) {
                    if (!catalogIdToFieldToCategoryKeyToId.containsKey(catalogId)) {
                        catalogIdToFieldToCategoryKeyToId.put(catalogId, new Map<String, Map<String, Id>>());
                    }
                    catalogIdToFieldToCategoryKeyToId.get(catalogId).put(fieldApiName, fieldMap.get(catalogId));
                }
            }
        }

        private void findExistingAssignments() {
            Set<Id> allCategoryIds = new Set<Id>();

            for (Id catalogId : this.catalogIdToFieldToCategoryKeyToId.keySet()) {
                Map<String, Map<String, Id>> fieldMap = this.catalogIdToFieldToCategoryKeyToId.get(catalogId);
                for (String fieldApiName : fieldMap.keySet()) {
                    Map<String, Id> catMap = fieldMap.get(fieldApiName);
                    allCategoryIds.addAll(catMap.values());
                }
            }

            this.assignmentMap = new Map<String, ProductCategoryProduct>();

            if (allCategoryIds.isEmpty()) return;

            for (ProductCategoryProduct pcp : [
                SELECT Id, ProductId, ProductCategoryId
                FROM ProductCategoryProduct
                WHERE ProductId IN :productToCurrentCategoriesByField.keySet()
                AND ProductCategoryId IN :allCategoryIds
            ]) {
                this.assignmentMap.put(assignmentKey(pcp.ProductCategoryId, pcp.ProductId), pcp);
            }
        }

        public Set<String> getNewCategoryKeys(Id productId, String fieldApiName) {
            return productToCurrentCategoriesByField.get(productId)?.get(fieldApiName);
        }

        public Set<String> getOldCategoryKeys(Id productId, String fieldApiName) {
            return productToOldCategoriesByField.get(productId)?.get(fieldApiName);
        }

        public Id getCatalogId(Id productId) {
            String orgChannelKey = productToOrgChannelKey.get(productId);
            return orgChannelKeyToCatalogId.get(orgChannelKey);
        }

        public Id getCatalogCategory(Id catalogId, String categoryKey, String fieldApiName) {
            if (catalogId == null || String.isBlank(categoryKey) || String.isBlank(fieldApiName)) {
                return null;
            }
            if (catalogIdToFieldToCategoryKeyToId == null) {
                return null;
            }

            Map<String, Map<String, Id>> fieldToMap = catalogIdToFieldToCategoryKeyToId.get(catalogId);
            if (fieldToMap == null) {
                return null;
            }

            Map<String, Id> categoryMap = fieldToMap.get(fieldApiName);

            if (categoryMap != null && categoryMap.containsKey(categoryKey)) {
                return categoryMap.get(categoryKey);
            }

            if (categoryKey == DEFAULT_CATEGORY) {
                if (categoryMap != null && categoryMap.containsKey(DEFAULT_CATEGORY)) {
                    return categoryMap.get(DEFAULT_CATEGORY);
                }

                if (shouldUseSharedUnassignedCategory(fieldApiName)) {
                    Map<String, Id> sharedDefaultMap = fieldToMap.get(US_SHARED_UNASSIGNED_SOURCE_FIELD);
                    if (sharedDefaultMap != null) {
                        return sharedDefaultMap.get(DEFAULT_CATEGORY);
                    }
                }
            }

            return null;
        }

        private Boolean shouldUseSharedUnassignedCategory(String fieldApiName) {
            return fieldApiName == 'B2B_Accessories_Product_Category__c'
                || fieldApiName == 'B2B_Marketing_Materials_Product_Category__c'
                || fieldApiName == 'B2B_Lamp_Brand__c';
        }

        public Id getSharedUsDefaultCategoryId(Id catalogId) {
            if (catalogId == null || catalogIdToFieldToCategoryKeyToId == null) return null;

            Map<String, Map<String, Id>> fieldToMap = catalogIdToFieldToCategoryKeyToId.get(catalogId);
            if (fieldToMap == null) return null;

            Map<String, Id> sharedDefaultMap = fieldToMap.get(US_SHARED_UNASSIGNED_SOURCE_FIELD);
            if (sharedDefaultMap == null) return null;

            return sharedDefaultMap.get(DEFAULT_CATEGORY);
        }

        public Boolean isProductAssignedToCategory(Id categoryId, Id productId) {
            if (categoryId == null || productId == null) return false;
            return assignmentMap.containsKey(assignmentKey(categoryId, productId));
        }

        public Id getProductCategoryProductId(Id categoryId, Id productId) {
            if (categoryId == null || productId == null) return null;
            return assignmentMap.get(assignmentKey(categoryId, productId))?.Id;
        }
    }

    private class AssignmentDelta {
        Set<String> toAdd;
        Set<String> toRemove;
    }

    public virtual class DefaultCategoryChecker {
        public virtual Boolean shouldAssignDefaultCategory(Product2 product, Product2 oldProduct) {
            if (product.IsShippingProduct__c) return false;

            Boolean allEmpty = true;

            for (String fieldApiName : PRODUCT_FIELD_TO_B2B_FIELD_NAME.keySet()) {
                String fieldValue = (String) product.get(fieldApiName);
                if (!String.isBlank(fieldValue)) {
                    allEmpty = false;
                    break;
                }
            }

            return allEmpty;
        }
    }

    private static Map<String, Set<String>> initActiveSparepartProductCategories() {
        Map<String, Set<String>> result = new Map<String, Set<String>>();

        for (String fieldApiName : PRODUCT_FIELD_TO_B2B_FIELD_NAME.keySet()) {
            Set<String> activeCategories = new Set<String>();
            Schema.DescribeFieldResult fieldDescribe =
                Product2.SObjectType.getDescribe().fields.getMap().get(fieldApiName).getDescribe();

            for (Schema.PicklistEntry entry : fieldDescribe.getPicklistValues()) {
                if (entry.isActive()) {
                    activeCategories.add(entry.getValue());
                }
            }
            result.put(fieldApiName, activeCategories);
        }

        return result;
    }

    @TestVisible
    private static Set<String> parseCategoryMultiPicklist(String multiPicklist) {
        Set<String> result = new Set<String>();

        if (String.isBlank(multiPicklist)) return result;

        for (String cat : multiPicklist.split(';')) {
            if (!String.isBlank(cat.trim())) {
                result.add(cat.trim());
            }
        }

        return result;
    }

    @TestVisible
    private static String assignmentKey(Id categoryId, Id productId) {
        return String.valueOf(categoryId) + '-' + String.valueOf(productId);
    }

    private static AssignmentDelta calculateAssignmentDelta(Set<String> newKeys, Set<String> oldKeys) {
        AssignmentDelta delta = new AssignmentDelta();
        delta.toAdd = new Set<String>(newKeys == null ? new Set<String>() : newKeys);
        delta.toAdd.removeAll(oldKeys == null ? new Set<String>() : oldKeys);

        delta.toRemove = new Set<String>(oldKeys == null ? new Set<String>() : oldKeys);
        delta.toRemove.removeAll(newKeys == null ? new Set<String>() : newKeys);

        return delta;
    }

    @TestVisible
    private static Map<String, Id> fetchProductCatalogsByOrgChannelKey(Set<String> salesOrgs, Set<String> distributionChannels) {
        Map<String, Id> result = new Map<String, Id>();

        for (ProductCatalog catalog : [
            SELECT Id, SalesOrg__c, DistributionChannel__c
            FROM ProductCatalog
            WHERE SalesOrg__c IN :salesOrgs
            AND DistributionChannel__c IN :distributionChannels
        ]) {
            String key = catalog.SalesOrg__c + '-' + catalog.DistributionChannel__c;
            result.put(key, catalog.Id);
        }

        return result;
    }

    @TestVisible
    private static Map<Id, Map<String, Id>> fetchCategoryKeyToIdMapByCatalog(
        Set<Id> catalogIds,
        Set<String> allCategoryKeys,
        String fieldApiName
    ) {
        Map<Id, Map<String, Id>> result = new Map<Id, Map<String, Id>>();
        String b2bFieldName = PRODUCT_FIELD_TO_B2B_FIELD_NAME.get(fieldApiName);

        if (String.isBlank(b2bFieldName)
            || catalogIds == null || catalogIds.isEmpty()
            || allCategoryKeys == null || allCategoryKeys.isEmpty()) {
            return result;
        }

        for (ProductCategory category : [
            SELECT Id, CatalogId, B2B_ProductCategory__c, B2B_Field_Name__c
            FROM ProductCategory
            WHERE CatalogId IN :catalogIds
            AND B2B_ProductCategory__c IN :allCategoryKeys
            AND B2B_Field_Name__c = :b2bFieldName
        ]) {
            if (!result.containsKey(category.CatalogId)) {
                result.put(category.CatalogId, new Map<String, Id>());
            }
            result.get(category.CatalogId).put(category.B2B_ProductCategory__c, category.Id);
        }

        return result;
    }
}