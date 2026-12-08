public without sharing class ProductTriggerHandler extends TriggerHandler {
    private List<Product2> newRecords;
    private Map<Id, Product2> oldMap;

    public ProductTriggerHandler() {
        super();
        this.newRecords = (List<Product2>) Trigger.new;
        this.oldMap = (Map<Id, Product2>) Trigger.oldMap;
    }

    public override void beforeInsert() {
        B2B_ProductCategoryAssignmentService.assignDefaultCategoryIfNeeded(this.newRecords);
    }

    public override void afterInsert() {
        ProductService.assignToPriceBooks(this.newRecords);
        B2B_ProductCategoryAssignmentService.manageCategoryAssignments(this.newRecords);
        Product_FallbackImageController.handleShopFlagTransition(this.newRecords, null, true);
    }

    public override void beforeUpdate() {
        B2B_ProductCategoryAssignmentService.assignDefaultCategoryIfNeeded(this.newRecords, this.oldMap);
    }

    public override void afterUpdate() {
        B2B_ProductSubstitutionService.updateSubstitutedProducts(this.newRecords, this.oldMap);
        B2B_ProductCategoryAssignmentService.manageCategoryAssignments(this.newRecords, this.oldMap);
        Product_FallbackImageController.handleShopFlagTransition(this.newRecords, this.oldMap, false);
    }
}