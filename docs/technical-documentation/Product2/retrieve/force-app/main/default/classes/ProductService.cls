public inherited sharing class ProductService {
    public static final String NAME_SAP_PRICEBOOK = 'SAP Pricebook';
    public static void assignToPriceBooks(List<Product2> newProducts) {
        List<PricebookEntry> pricebookEntries = new List<PricebookEntry>();
        for (Pricebook2 pricebook : [
            SELECT Id
            FROM Pricebook2
            WHERE
                IsActive = true
                AND
                (
                    IsStandard = true
                    OR
                    Name = :NAME_SAP_PRICEBOOK
                )
        ]) {
            for (Product2 newProduct : newProducts) {
                pricebookEntries.add(new PricebookEntry(
                    Pricebook2Id = pricebook.Id,
                    Product2Id = newProduct.Id,
                    UnitPrice = 1,
                    IsActive = true
                ));
            }
        }
        insert pricebookEntries;
    }
}