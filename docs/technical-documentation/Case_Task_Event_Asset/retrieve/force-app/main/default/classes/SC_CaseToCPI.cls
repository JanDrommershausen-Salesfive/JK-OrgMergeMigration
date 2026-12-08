/**
 * @description       : 
 * @author            : Patrick Bartosch
 * @group             : 
 * @last modified on  : 01-22-2025
 * @last modified by  : Skerdilaid Gjoni (skerdilaid.gjoni@lhind.dlh.de)
**/
public class SC_CaseToCPI {

    @AuraEnabled(cacheable=false)
    public static String processRequest(Id workOrderId) {
        WorkOrder rec = [SELECT Case.Id,
                        Case.AccountId,
                        Case.ContactId,
                        Case.CreatedDate,
                        Case.ClosedDate,
                        Case.AssetId,
                        Case.Reason,
                        Case.Priority,
                        Case.Status,
                        Case.Description,
                        Case.Type,
                        Case.Internal_Comments__c,
                        Case.Subject,
                        Case.IsClosed,
                        Case.CaseNumber,
                        Case.Account.SapIntegrationId__c,
                        Case.SecurityOfficerInformed__c,
                        SC_WarrantyTerms__c,
                        SC_SerialNo__c,
                        SC_InstallDate__c,
                        SC_AffectedProduct__c,
                        Asset.Address,
                        SC_SAPPlant_Formula__c,
                        SC_TechnicalDescription__c,
                        SC_ManufactureDate__c,
                        SC_ProblemCode__c,
                        SC_ProblemDescription__c,
                        SC_ReasonCode__c,
                        SC_ReasonDescription__c ,
                        Case.SAP_Fields_filled__c
                        FROM WorkOrder
                        WHERE WorkOrder.Id =: workOrderId
                        LIMIT 1];
        
        if(rec.Case == null || !rec.Case.SAP_Fields_filled__c){
            return null;
        } else {
            return SC_SAPTransfer.transferCase(rec);
        }
    }

}