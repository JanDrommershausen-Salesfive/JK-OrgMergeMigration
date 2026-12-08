/**
 * @description Thin @AuraEnabled entry point for the "Create Order in SAP" action on the Quote record page. All logic lives in
 *              QuoteSapOrderService. Two calls: reserve (writes the quote), then send (callout). The service never throws.
 */
public with sharing class QuoteSapOrderController {

    /** pre-flight checks without SAP (no callout, no DML) */
    @AuraEnabled
    public static List<QuoteSapSimulateService.Issue> validate(Id quoteId) {
        return new QuoteSapOrderService().validate(quoteId);
    }

    /** call 1: reserves the quote for sending (DML only, no callout) */
    @AuraEnabled
    public static QuoteSapOrderService.Result reserve(Id quoteId) {
        return new QuoteSapOrderService().reserve(quoteId);
    }

    /** call 2: sends the reserved quote to SAP and writes the outcome */
    @AuraEnabled
    public static QuoteSapOrderService.Result send(Id quoteId) {
        return new QuoteSapOrderService().send(quoteId);
    }
}