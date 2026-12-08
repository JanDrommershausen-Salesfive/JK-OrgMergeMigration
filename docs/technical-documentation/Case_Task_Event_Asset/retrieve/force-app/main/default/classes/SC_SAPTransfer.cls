/**
 * @description       : Handles the transfer of WorkOrder, Service Appointment, Materials (Products) and Case data to SAP.
 * @author            : Patrick Bartosch
 * @group             : 
 * @last modified on  : 07-13-2026
 * @last modified by  : Skerdilaid Gjoni (skerdilaid.gjoni@lhind.dlh.de)
**/
public class SC_SAPTransfer {

    public static String transferCase(WorkOrder rec)
    {
        Account acc = [SELECT ShippingAddress FROM Account WHERE Id =: rec.Case.AccountId];
        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:SAP_Services/http/sf/servicenotification');
        req.setMethod('POST');
        req.setBody('{"Id":"'+rec.Case.Id+'","AccountId":"'+rec.Case.AccountId+'","SAPAccountId__c":"'+rec.Case.Account.SapIntegrationId__c+'","ContactId":"'+rec.Case.ContactId+'","CreatedDate":"'+rec.Case.CreatedDate+'","ClosedDate":"'+rec.Case.ClosedDate+'","CaseNumber":"'+rec.Case.CaseNumber+'","AssetId":"'+rec.Case.AssetId+'","ExternalIdentifier":"???","Reason":"'+rec.Case.Reason+'","Priority":"'+rec.Case.Priority+'","Status":"'+rec.Case.Status+'","SAPPlant__c":"'+rec.SC_SAPPlant_Formula__c+'","Description":"'+rec.Case.Description+'","Type":"'+rec.Case.Type+'","Comments":"'+rec.Case.Internal_Comments__c+'","Subject":"'+rec.Case.Subject+'","WarrantyTerms":"'+rec.SC_WarrantyTerms__c+'","SerialNo":"'+rec.SC_SerialNo__c+'","DateOfInstallation":"'+rec.SC_InstallDate__c+'","AffectedDevice__c":"'+rec.SC_SerialNo__c+'","Location":"'+acc.ShippingAddress+'","TechnicalDescription__c":"'+rec.SC_TechnicalDescription__c+'","ManufacturingDate__c":"'+rec.SC_ManufactureDate__c+'","Problemcode1__c":"9999","Problemcode2__c":"9999","Problemcode3__c":"'+rec.SC_ProblemCode__c+'","Problemcode4__c":"'+rec.SC_ProblemCode__c+'","ProblemDescription":"'+rec.SC_ProblemDescription__c+'","Reasoncode1__c":"'+rec.SC_ReasonCode__c+'","Reasoncode2__c":"'+rec.SC_ReasonCode__c+'","ReasonDescription__c":"'+rec.SC_ReasonDescription__c+'","SecurityOfficerInformed__c":"'+rec.Case.SecurityOfficerInformed__c+'"}');
        
        
        HttpResponse res = SC_Utils.sendRequest(req);
        
        if(res.getStatusCode() == 200 || res.getStatusCode() == 201) {
            Map<String, Object> m = (Map<String, Object>) JSON.deserializeUntyped(res.getBody().replace('id', '"id"').replace('sapEnvironment', '"sapEnvironment"').replace('created', '"created"'));
            String responseId = m.get('id').toString();
            System.debug('m: '+m);
            System.debug('responseId: '+responseId);
            return responseId;
        } else {
            System.debug('Case Transfer failed. Got HTTP status code: ' + res.getStatusCode());
            System.debug(res.getBody());  
            return null;
        }
    }

    public static List<String> transferWorkOrder(WorkOrder rec, String sapNotificationId){
        List<String> errorMessages = new List<String>();
        
        // WORK ORDER NOT YET TRANSFERRED
        if(String.isBlank(rec.SC_SAPServiceOrder__c)){
            // Prepare Work Order Request DTO
            SapApi_Serviceorder.RequestDto serviceOrderRequest = new SapApi_Serviceorder.RequestDto();
            serviceOrderRequest.Id = rec.Id;
            // serviceOrderRequest.AccountId = rec.Account.SapIntegrationId__c;
            // serviceOrderRequest.AccountTechnicalLocation_c = rec.SC_Original_Account_Technical_Location__c;

            serviceOrderRequest.AccountId = rec.SC_Account_Sap_Integration_Id__c;
            serviceOrderRequest.AccountTechnicalLocation_c = rec.SC_Account_Technical_Location__c;

            serviceOrderRequest.ContactId = rec.ContactId;
            serviceOrderRequest.Case_c = rec.CaseId;
            serviceOrderRequest.SAPNotification = sapNotificationId;
            serviceOrderRequest.WorkOrderNumber = rec.WorkOrderNumber;
            serviceOrderRequest.ExternalIdentifier = String.isNotBlank(rec.SC_SAPServiceOrder__c) ? rec.SC_SAPServiceOrder__c : '' ;
            serviceOrderRequest.SAPPlant_c = rec.SC_SAPPlant_Formula__c;
            serviceOrderRequest.WorkOrderStartDate = rec.SC_ServiceStartDate__c + '';
            serviceOrderRequest.WorkOrderEndDate = rec.SC_ServiceEndDate__c + '';
            serviceOrderRequest.Priority = rec.Priority;
            serviceOrderRequest.AssetId = rec.AssetId;
            serviceOrderRequest.AffectedDevice_c = rec.SC_SerialNo__c;
            serviceOrderRequest.WarrantyInformation_c = rec.SC_WarrantyTerms__c;
            serviceOrderRequest.ServiceCrew = 'NL_DUMMY';
            serviceOrderRequest.ServiceCrewAccountId_c = rec.SC_Service_Crew_Account_Id__c;
            serviceOrderRequest.Difficulty_c = rec.SC_DifficultyAssessment__c;
            serviceOrderRequest.InstallDate_c = rec.SC_InstallDate__c + '';
            serviceOrderRequest.LinkedEquipment_c = '1337';
            serviceOrderRequest.TechnicalDescription_c = rec.SC_TechnicalDescription__c;
            serviceOrderRequest.ManufacturingDate_c = rec.SC_ManufactureDate__c + '';
            serviceOrderRequest.TraveledDistance_c = '???';
            serviceOrderRequest.TechnicallyApproved_c = '???';
            serviceOrderRequest.Problemcode1_c = rec.SC_ProblemCode__c;
            serviceOrderRequest.Problemcode2_c = '??';
            serviceOrderRequest.Problemcode3_c = '??';
            serviceOrderRequest.Problemcode4_c = '??';
            serviceOrderRequest.ProblemDescription_c = rec.SC_ProblemDescription__c;
            serviceOrderRequest.Reasoncode1_c = rec.SC_ReasonCode__c;
            serviceOrderRequest.Reasoncode2_c = '??';
            serviceOrderRequest.ReasonDescription_c = rec.SC_ReasonDescription__c;
            serviceOrderRequest.WorkTypeId = rec.WorkTypeId;
            serviceOrderRequest.WorkTypeEstimation = toWorkTypeEstimationHours(rec);
            serviceOrderRequest.ServiceType_c = rec.SC_ServiceType__c;
            serviceOrderRequest.Subtotal = rec.Subtotal + '';
            serviceOrderRequest.TotalPrice = rec.TotalPrice + '';
            serviceOrderRequest.Tax = rec.Tax + '';
            serviceOrderRequest.WorkCenterId_c = rec.Account.SC_SAP_Work_Center_ID__c;

            // BEGIN TRANSFER OF WO
            SapApi_Serviceorder.ResponseDto serviceOrderResponse = null;
            try {
                serviceOrderResponse = SapApi_Serviceorder.send(serviceOrderRequest);
                rec.SC_SAPServiceOrder__c = serviceOrderResponse.id;
                rec.SC_TransfertoSAP_Completed_Date__c = System.now();
            }catch(Exception ex){
                String errorMessage = 'WorkOrder Transfer failed. Error Message: ' + ex.getMessage();
                errorMessages.add(errorMessage);
            }
            // END TRANSFER OF WO

            // BEGIN TRANSFER OF SA and ProdConsumed
            try{
                
                if(serviceOrderResponse!= null){
                    SC_ServiceAppointmentToCPI.processRequest(rec.Id, serviceOrderResponse.id);
                }
                
            } catch (Exception ex) {
                System.debug('SC_SAPTransfer.transferWorkOrder: ServiceAppointment Transfer failed.');
                System.debug(ex.getStackTraceString());
                System.debug(ex.getLineNumber());
                System.debug(ex.getMessage());
                String errorMessage = 'ServiceAppointment Transfer failed. Error Message: ' + ex.getMessage();
                errorMessages.add(errorMessage);
            }
            // END TRANSFER OF SA and ProdConsumed

            // UPDATE WORK ORDER RECORD
            try {
                update rec;
            } catch(System.Exception ex){
                System.debug('SC_SAPTransfer.transferWorkOrder: exception happened:');
                System.debug(ex);
                String errorMessage = 'An error occurred while updating the Work Order Salesforce record: ' + ex.getMessage();
                errorMessages.add(errorMessage);
            }
        } 

        else { // WORK ORDER IS ALREADY TRANSFERRED
            Boolean saTransfered = false;
            // BEGIN TRANSFER OF SA
            try{
                SC_ServiceAppointmentToCPI.processRequest(rec.Id, rec.SC_SAPServiceOrder__c);
                saTransfered = true;
            } catch (Exception ex) {
                String errorMessage = 'ServiceAppointment Transfer failed. Error Message: ' + ex.getMessage();
                errorMessages.add(errorMessage);
            }
            // END TRANSFER OF SA
            // UPDATE WORK ORDER RECORD
            if(saTransfered){
                try {
                    rec.SC_TransfertoSAP_Completed_Date__c = System.now();
                    update rec;
                } catch(System.Exception ex){
                    System.debug('SC_SAPTransfer.transferWorkOrder: exception happened:');
                    System.debug(ex);
                    String errorMessage = 'An error occurred while updating the Work Order Salesforce record: ' + ex.getMessage();
                    errorMessages.add(errorMessage);
                    // AuraHandledException ahe = new AuraHandledException(errorMessage);
                    // ahe.setMessage(errorMessage);
                    // throw ahe;
                }
            }
            // END UPDATE WORK ORDER RECORD
        }
        // Prepare response
        return errorMessages;
    }

    public static String transferWorkOrderOnly(WorkOrder rec, String sapNotificationId){
        if(rec == null){
            return null;
        }
        SapApi_Serviceorder.RequestDto serviceOrderRequest = new SapApi_Serviceorder.RequestDto();
        serviceOrderRequest.Id = rec.Id;
        // serviceOrderRequest.AccountId = rec.Account.SapIntegrationId__c;
        // serviceOrderRequest.AccountTechnicalLocation_c = rec.SC_Original_Account_Technical_Location__c;

        serviceOrderRequest.AccountId = rec.SC_Account_Sap_Integration_Id__c;
        serviceOrderRequest.AccountTechnicalLocation_c = rec.SC_Account_Technical_Location__c;
        serviceOrderRequest.ContactId = rec.ContactId;
        serviceOrderRequest.Case_c = rec.CaseId;
        serviceOrderRequest.SAPNotification = sapNotificationId;
        serviceOrderRequest.WorkOrderNumber = rec.WorkOrderNumber;
        serviceOrderRequest.ExternalIdentifier = String.isNotBlank(rec.SC_SAPServiceOrder__c)
            ? rec.SC_SAPServiceOrder__c
            : '';
        serviceOrderRequest.SAPPlant_c = rec.SC_SAPPlant_Formula__c;
        serviceOrderRequest.WorkOrderStartDate = rec.SC_ServiceStartDate__c + '';
        serviceOrderRequest.WorkOrderEndDate = rec.SC_ServiceEndDate__c + '';
        serviceOrderRequest.Priority = rec.Priority;
        serviceOrderRequest.AssetId = rec.AssetId;
        serviceOrderRequest.AffectedDevice_c = rec.SC_SerialNo__c;
        serviceOrderRequest.WarrantyInformation_c = rec.SC_WarrantyTerms__c;
        serviceOrderRequest.ServiceCrew = 'NL_DUMMY';
        serviceOrderRequest.ServiceCrewAccountId_c= rec.SC_Service_Crew_Account_Id__c;
        serviceOrderRequest.Difficulty_c = rec.SC_DifficultyAssessment__c;
        serviceOrderRequest.InstallDate_c = rec.SC_InstallDate__c + '';
        serviceOrderRequest.LinkedEquipment_c = '1337';
        serviceOrderRequest.TechnicalDescription_c = rec.SC_TechnicalDescription__c;
        serviceOrderRequest.ManufacturingDate_c = rec.SC_ManufactureDate__c + '';
        serviceOrderRequest.TraveledDistance_c = '???';
        serviceOrderRequest.TechnicallyApproved_c = '???';
        serviceOrderRequest.Problemcode1_c = rec.SC_ProblemCode__c;
        serviceOrderRequest.Problemcode2_c = '??';
        serviceOrderRequest.Problemcode3_c = '??';
        serviceOrderRequest.Problemcode4_c = '??';
        serviceOrderRequest.ProblemDescription_c = rec.SC_ProblemDescription__c;
        serviceOrderRequest.Reasoncode1_c = rec.SC_ReasonCode__c;
        serviceOrderRequest.Reasoncode2_c = '??';
        serviceOrderRequest.ReasonDescription_c = rec.SC_ReasonDescription__c;
        serviceOrderRequest.WorkTypeId = rec.WorkTypeId;
        serviceOrderRequest.WorkTypeEstimation = toWorkTypeEstimationHours(rec);
        serviceOrderRequest.ServiceType_c = rec.SC_ServiceType__c;
        serviceOrderRequest.Subtotal = rec.Subtotal + '';
        serviceOrderRequest.TotalPrice = rec.TotalPrice + '';
        serviceOrderRequest.Tax = rec.Tax + '';
        serviceOrderRequest.WorkCenterId_c = rec.Account.SC_SAP_Work_Center_ID__c;

        try {
            SapApi_Serviceorder.ResponseDto serviceOrderResponse = SapApi_Serviceorder.send(serviceOrderRequest);
            return serviceOrderResponse.id;
        } catch(Exception ex) {
            String errorMessage = String.format(System.Label.SC_WO_WorkOrder_Transfer_Failed, new List<String>{ex.getMessage()});
            AuraHandledException ahe = new AuraHandledException(errorMessage);
            ahe.setMessage(errorMessage);
            throw ahe;
        }
    }

    // Germany-only lightweight Service Order creation (header fields only).
    public static String transferWorkOrderHeaderDE(WorkOrder rec){
        if(rec == null){
            return null;
        }
        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:SAP_Services/http/sf/serviceorder');
        req.setMethod('POST');
        Map<String, Object> payload = new Map<String, Object>{
            'WorkOrderNumber' => rec.WorkOrderNumber,
            'AccountId' => rec.SC_Account_Sap_Integration_Id__c,
            'AccountTechnicalLocation__c' => rec.SC_Account_Technical_Location__c,
            'ProblemCode' => rec.SC_ProblemCode__c,
            'ProblemDescription' => rec.SC_ProblemDescription__c,
            'SAPPlant__c' => rec.SC_SAPPlant_Formula__c,
            'AssetId' => rec.AssetId,
            'AffectedDevice__c' => rec.SC_SerialNo__c,
            'Priority' => rec.Priority,
            'StartDate' => rec.CreatedDate,
            'Status' => rec.Status,
            'ServiceCrew' => rec.SC_Service_Partner__r != null ? rec.SC_Service_Partner__r.SC_SAP_Work_Center_ID__c : null,
            'ServiceCrewAccountId__c'=> rec.SC_Service_Crew_Account_Id__c,
            'ServiceType__c' => rec.SC_ServiceType__c,
            'WorkTypeEstimation' => toWorkTypeEstimationHours(rec)
        };
        req.setBody(JSON.serialize(payload));
        HttpResponse res = SC_Utils.sendRequest(req);
        if(res != null && (res.getStatusCode() == 200 || res.getStatusCode() == 201)) {
            return parseSapIdFromResponse(res.getBody());
        }
        System.debug('transferWorkOrderHeaderDE failed. Status: ' + (res != null ? res.getStatusCode() : null));
        if(res != null) {
            System.debug(res.getBody());
        }
        return null;
    }

    private static Decimal toWorkTypeEstimationHours(WorkOrder rec) {
        if(rec == null || rec.WorkTypeId == null) {
            return null;
        }

        WorkType workTypeRecord = rec.WorkType;
        if(workTypeRecord == null || workTypeRecord.EstimatedDuration == null) {
            List<WorkType> workTypes = [
                SELECT EstimatedDuration, DurationType
                FROM WorkType
                WHERE Id = :rec.WorkTypeId
                LIMIT 1
            ];
            if(workTypes.isEmpty() || workTypes[0].EstimatedDuration == null) {
                return null;
            }
            workTypeRecord = workTypes[0];
        }

        String durationType = workTypeRecord.DurationType;
        if(durationType == 'Minutes') {
            return workTypeRecord.EstimatedDuration / 60;
        }
        if(durationType == 'Hours') {
            return workTypeRecord.EstimatedDuration;
        }
        if(durationType == 'Days') {
            return workTypeRecord.EstimatedDuration * 24;
        }
        return workTypeRecord.EstimatedDuration;
    }

    /*
    // Germany-only lightweight status update for Service Order.
    // Status update callouts are no longer used.
    public static void transferWorkOrderStatusUpdateDE(WorkOrder rec){
        if(rec == null){
            return;
        }
        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:SAP_Services/http/sf/serviceorder');
        req.setMethod('PATCH');
        Map<String, Object> payload = new Map<String, Object>{
            'Id' => rec.Id,
            'SapServiceOrder__c' => rec.SC_SAPServiceOrder__c,
            'WorkOrderNumber' => rec.WorkOrderNumber,
            'Status' => rec.Status
        };
        req.setBody(JSON.serialize(payload));
        HttpResponse res = SC_Utils.sendRequest(req);
        if(res == null || (res.getStatusCode() != 200 && res.getStatusCode() != 201 && res.getStatusCode() != 204)) {
            System.debug('transferWorkOrderStatusUpdateDE failed. Status: ' + (res != null ? res.getStatusCode() : null));
            if(res != null) {
                System.debug(res.getBody());
            }
        }
    }
    */

    public class MaterialPlanningBatchResult {
        public String errorMessage;
        public Boolean missingMaterial = true;
    }

    // Germany-only material planning transfer (Products Required).
    public static MaterialPlanningBatchResult transferMaterialPlanningBatchWithResult(
        WorkOrder wo,
        List<ProductRequired> productRequiredRows,
        String locationSapId,
        Map<String, Object> shippingAddress
    ){
        MaterialPlanningBatchResult result = new MaterialPlanningBatchResult();
        if(wo == null || productRequiredRows == null || productRequiredRows.isEmpty()){
            result.errorMessage = 'Missing work order or product required.';
            return result;
        }
        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:SAP_Services/http/sf/serviceorder/material');
        req.setMethod('POST');

        List<Map<String, Object>> materials = new List<Map<String, Object>>();
        for(ProductRequired pr : productRequiredRows){
            materials.add(new Map<String, Object>{
                'ProductRequiredId' => pr.Id,
                'SKU' => pr.Product2 != null ? pr.Product2.ProductCode : null,
                'Quantity' => pr.QuantityRequired,
                'Location' => locationSapId
            });
        }

        Map<String, Object> payload = new Map<String, Object>{
            'SapServiceOrderId' => wo.SC_SAPServiceOrder__c,
            'WorkOrderId' => wo.Id,
            'WorkOrderNumber' => wo.WorkOrderNumber,
            'ShippingAddress' => shippingAddress,
            'Materials' => materials
        };
        req.setBody(JSON.serialize(payload));
        HttpResponse res = SC_Utils.sendRequest(req);
        if(res == null || (res.getStatusCode() != 200 && res.getStatusCode() != 201 && res.getStatusCode() != 204)) {
            System.debug('transferMaterialPlanningBatch failed. Status: ' + (res != null ? res.getStatusCode() : null));
            if(res != null) {
                System.debug(res.getBody());
                String sapError = getErrorMessageFromSapResponse(res.getBody());
                if(!String.isBlank(sapError)) {
                    result.errorMessage = sapError;
                    return result;
                }
                result.errorMessage = res.getBody();
                return result;
            }
            result.errorMessage = 'No response from SAP.';
            return result;
        }
        if(res != null && !String.isBlank(res.getBody())) {
            System.debug('Successful response body');
            System.debug(res.getBody());
            Boolean parsedMissingMaterial = parseMissingMaterialFromResponse(res.getBody());
            if(parsedMissingMaterial != null) {
                result.missingMaterial = parsedMissingMaterial;
            }
        }
        return result;
    }

    public static String transferMaterialPlanningBatch(
        WorkOrder wo,
        List<ProductRequired> productRequiredRows,
        String locationSapId,
        Map<String, Object> shippingAddress
    ){
        MaterialPlanningBatchResult result = transferMaterialPlanningBatchWithResult(
            wo,
            productRequiredRows,
            locationSapId,
            shippingAddress
        );
        return result != null ? result.errorMessage : 'Unknown material planning transfer error.';
    }

    // Germany-only placeholder. Duplicate for payload divergence without affecting BeNeLux.
    public static String transferWorkOrderOnlyDE(WorkOrder rec, String sapNotificationId){
        if(rec == null){
            return null;
        }
        String servicePartnerWorkCenterId = rec.SC_Service_Partner__r != null
            ? rec.SC_Service_Partner__r.SC_SAP_Work_Center_ID__c
            : null;
        SapApi_Serviceorder.RequestDto serviceOrderRequest = new SapApi_Serviceorder.RequestDto();
        serviceOrderRequest.Id = rec.Id;
        serviceOrderRequest.AccountId = rec.SC_Account_Sap_Integration_Id__c;
        serviceOrderRequest.AccountTechnicalLocation_c = rec.SC_Account_Technical_Location__c;
        serviceOrderRequest.ContactId = rec.ContactId;
        serviceOrderRequest.Case_c = rec.CaseId;
        serviceOrderRequest.SAPNotification = sapNotificationId;
        serviceOrderRequest.WorkOrderNumber = rec.WorkOrderNumber;
        serviceOrderRequest.ExternalIdentifier = String.isNotBlank(rec.SC_SAPServiceOrder__c)
            ? rec.SC_SAPServiceOrder__c
            : '';
        serviceOrderRequest.SAPPlant_c = rec.SC_SAPPlant_Formula__c;
        serviceOrderRequest.WorkOrderStartDate = rec.SC_ServiceStartDate__c + '';
        serviceOrderRequest.WorkOrderEndDate = rec.SC_ServiceEndDate__c + '';
        serviceOrderRequest.Priority = rec.Priority;
        serviceOrderRequest.AssetId = rec.AssetId;
        serviceOrderRequest.AffectedDevice_c = rec.SC_SerialNo__c;
        serviceOrderRequest.WarrantyInformation_c = rec.SC_WarrantyTerms__c;
        serviceOrderRequest.ServiceCrew = servicePartnerWorkCenterId;
        serviceOrderRequest.ServiceCrewAccountId_c= rec.SC_Service_Crew_Account_Id__c;
        serviceOrderRequest.Difficulty_c = rec.SC_DifficultyAssessment__c;
        serviceOrderRequest.InstallDate_c = rec.SC_InstallDate__c + '';
        serviceOrderRequest.LinkedEquipment_c = '1337';
        serviceOrderRequest.TechnicalDescription_c = rec.SC_TechnicalDescription__c;
        serviceOrderRequest.ManufacturingDate_c = rec.SC_ManufactureDate__c + '';
        serviceOrderRequest.TraveledDistance_c = '???';
        serviceOrderRequest.TechnicallyApproved_c = '???';
        serviceOrderRequest.Problemcode1_c = rec.SC_ProblemCode__c;
        serviceOrderRequest.Problemcode2_c = '??';
        serviceOrderRequest.Problemcode3_c = '??';
        serviceOrderRequest.Problemcode4_c = '??';
        serviceOrderRequest.ProblemDescription_c = rec.SC_ProblemDescription__c;
        serviceOrderRequest.Reasoncode1_c = rec.SC_ReasonCode__c;
        serviceOrderRequest.Reasoncode2_c = '??';
        serviceOrderRequest.ReasonDescription_c = rec.SC_ReasonDescription__c;
        serviceOrderRequest.WorkTypeId = rec.WorkTypeId;
        serviceOrderRequest.WorkTypeEstimation = toWorkTypeEstimationHours(rec);
        serviceOrderRequest.ServiceType_c = rec.SC_ServiceType__c;
        serviceOrderRequest.Subtotal = rec.Subtotal + '';
        serviceOrderRequest.TotalPrice = rec.TotalPrice + '';
        serviceOrderRequest.Tax = rec.Tax + '';
        serviceOrderRequest.WorkCenterId_c = servicePartnerWorkCenterId;

        try {
            SapApi_Serviceorder.ResponseDto serviceOrderResponse = SapApi_Serviceorder.send(serviceOrderRequest);
            return serviceOrderResponse.id;
        } catch(Exception ex) {
            String errorMessage = String.format(System.Label.SC_WO_WorkOrder_Transfer_Failed, new List<String>{ex.getMessage()});
            AuraHandledException ahe = new AuraHandledException(errorMessage);
            ahe.setMessage(errorMessage);
            throw ahe;
        }
    }

    public static List<String> transferLampExchangeWO(Id woId){
        List<String> errorMessages = new List<String>();

        WorkOrder rec = [SELECT AccountId, AssetId, SC_Fixed_service_fee__c, WorkOrderNumber FROM WorkOrder WHERE Id =: woId];
        List<ProductRequired> prList = [SELECT Id, ProductRequiredNumber, ParentRecordId, ParentRecordType, Product2Id, Product2.IsActive, ProductName, QuantityRequired, QuantityUnitOfMeasure, SC_Material_Number__c, Product2.ExternalId FROM ProductRequired WHERE ParentRecordId =: woId];
        Account acc = [SELECT SapIntegrationId__c FROM Account WHERE Id =: rec.AccountId];
        Asset ass = [SELECT SapIntegrationId__c FROM Asset WHERE Id =: rec.AssetId];
        
        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:SAP_Services/http/sf/lampreplace/salesorder');
        req.setMethod('POST');
        req.setTimeout(60000);
        String payload = '{"Id":"'+rec.Id+'","Account":"'+acc.SapIntegrationId__c+'","Asset":"'+ass.SapIntegrationId__c+'","WorkOrderNumber":"'+rec.WorkOrderNumber+'","ServiceFee":"'+rec.SC_Fixed_service_fee__c+'","items":['; // "ActualDuration":"'+rec.ActualDuration+'","Distance":"'+rec.SC_SumTravelDistance__c+'",
        Boolean isFirst = true;
        for(ProductRequired pr : prList){
            if(!pr.Product2.IsActive){
                String errorMessage = 'Work Order has at least one non-active product on its Products Required list. Please make sure to use only active products and try again.';
                errorMessages.add(errorMessage);
                return errorMessages;
                // AuraHandledException ahe = new AuraHandledException(errorMessage);
                // ahe.setMessage(errorMessage);
                // throw ahe;
            }
            if(!isFirst){
                payload += ',';
            }
            payload += '{"ProductId":"'+pr.SC_Material_Number__c+'","Quantity":"'+pr.QuantityRequired+'"}';
            System.debug('{"ProductId":"'+pr.SC_Material_Number__c+'","Quantity":"'+pr.QuantityRequired+'"}');
            isFirst = false;
        }
        payload += ']}';
        req.setBody(payload);
        HttpResponse res = SC_Utils.sendRequest(req);
        if(res.getStatusCode() != 200 && res.getStatusCode() != 201) {
            System.debug('Lamp exchange transfer failed. Got HTTP status code: ' + res.getStatusCode());
            System.debug(res.getBody());  
            String errorMessage = 'WorkOrder Transfer failed. Got HTTP status code: ' + res.getStatusCode() + '\nError Message: ' + getErrorMessageFromSapResponse(res.getBody());
            errorMessages.add(errorMessage);
            return errorMessages;
            // AuraHandledException ahe = new AuraHandledException(errorMessage);
            // ahe.setMessage(errorMessage);
            // throw ahe;
        } else {
            System.debug(res.getBody());  
            Map<String, Object> m = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
            String responseId = m.get('id').toString();
            String salesOrderId = m.get('salesOrderId').toString();
            rec.SC_SAPServiceOrder__c = responseId;
            rec.SC_SAPSalesOrder__c = salesOrderId;
            rec.Status = 'Waiting for Payment';
            try{
                update rec;
            } catch(Exception e){
                String errorMessage = 'Failed to update WorkOrder record with Id : ' + rec.Id + '\nError Message: ' + e.getMessage();
                errorMessages.add(errorMessage);
                return errorMessages;
            }
            return errorMessages;
        }
    }

    // Germany-only placeholder. Duplicate for payload divergence without affecting BeNeLux.
    public static List<String> transferLampExchangeWO_DE(Id woId){
        return transferLampExchangeWO(woId);
    }

    @future (callout=true)
    public static void transferDispatchInfo(Id saId){
        ServiceAppointment saParent = [SELECT SchedStartTime, SchedEndTime, ParentRecordId FROM ServiceAppointment WHERE Id =: saId];
        List<AssignedResource> resources = [SELECT ServiceResource.Location.SAP_T001L_KUNNR__c FROM AssignedResource WHERE ServiceAppointmentId =: saId];
        AssignedResource ar = null;
        for(AssignedResource res : resources){
            if (res.ServiceResource != null && 
            res.ServiceResource.Location != null && 
            res.ServiceResource.Location.SAP_T001L_KUNNR__c != null){
                ar = res;
            }
        }
        if(ar == null){
            return;
        }

        if(saParent.ParentRecordId.getSObjectType().equals(WorkOrder.getSObjectType())){
            WorkOrder wo = [SELECT Id, Status, SC_SAPServiceOrder__c, Account.SC_SAP_Work_Center_ID__c FROM WorkOrder WHERE Id =: saParent.ParentRecordId];
            // Get WorkOrder so we have the SAP-Id in hand, update in SAP using this ID
            HttpRequest req = new HttpRequest();
            req.setEndpoint('callout:SAP_Services/http/sf/lampreplace/serviceorder');
            req.setMethod('PATCH');
            req.setBody('{"SAPServiceOrder__c":"'+wo.SC_SAPServiceOrder__c+'","Status":"'+wo.Status+'","SchedStartTime":"'+saParent.SchedStartTime+'","SchedEndTime":"'+saParent.SchedEndTime+'","SAP_T001L_KUNNR__c":"'+ar.ServiceResource.Location.SAP_T001L_KUNNR__c+'","Work_Center_ID__c":"'+wo.Account.SC_SAP_Work_Center_ID__c+'"}');

            HttpResponse res = SC_Utils.sendRequest(req);
            if(res.getStatusCode() == 200 || res.getStatusCode() == 201) {
                ServiceAppointment sa = new ServiceAppointment(Id = saId, SC_Transferred_to_SAP__c = true);
                update sa;
            } else {
                System.debug('Dispatch Info transfer failed. Got HTTP status code: ' + res.getStatusCode());
                System.debug(getErrorMessageFromSapResponse(res.getBody()));  
            }
        }
    }

    public static String transferProductsConsumed(Id pcId, Id workOrderId, String serviceOrderId, Id serviceAppointmentId){
        System.debug('pcId: '+pcId);
        System.debug('workOrderId: '+workOrderId);
        System.debug('serviceOrderId: '+serviceOrderId);
        System.debug('serviceAppointmentId: '+serviceAppointmentId);
        WorkOrder wo = [SELECT SC_ServiceType__c, SC_SAPPlant_Formula__c, SC_SAPServiceOrder__c, SC_SumTravelDistance__c FROM WorkOrder WHERE WorkOrder.Id =: workOrderId];
        ProductConsumed pc = [SELECT 	Id, 
                                        WorkOrderId, 
                                        WorkOrderLineItemId, 
                                        Description, 
                                        Discount, 
                                        ListPrice, 
                                        Product2Id, 
                                        Product2.ProductCode,
                                        ProductItemId, 
                                        ProductItem.Location.SapIntegrationId__c,
                                        QuantityConsumed, 
                                        QuantityUnitOfMeasure, 
                                        Subtotal, 
                                        TotalPrice, 
                                        UnitPrice 
                                FROM ProductConsumed
                                WHERE Id =: pcId];
        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:SAP_Services/http/sf/serviceconfirmation');
        req.setMethod('POST');
        req.setBody('{"RequestType": "PRDCONSUMED","Id":"'+pc.Id+'","SAPServiceOrder__c":"'+serviceOrderId+'","WorkOrderId":"'+pc.WorkOrderId+'","WorkOrderLineItemId":"'+pc.WorkOrderLineItemId+'","Description":"'+pc.Description+'","Discount":"'+pc.Discount+'","ListPrice":"'+pc.ListPrice+'","Product2Id":"'+pc.Product2Id+'","Productcode":"'+pc.Product2.ProductCode+'","ProductItemId":"'+pc.ProductItemId+'","QuantityConsumed":"'+pc.QuantityConsumed+'","QuantityUnitOfMeasure":"ST","Subtotal":"'+pc.Subtotal+'","TotalPrice":"'+pc.TotalPrice+'","UnitPrice":"'+pc.UnitPrice+'","SAPPlant__c":"'+wo.SC_SAPPlant_Formula__c+'","SAPStorageLocation__c":"'+pc.ProductItem.Location.SapIntegrationId__c+'","ServiceType__c":"'+wo.SC_ServiceType__c+'","ExternalMaterial__c":"","Project__c":"","CostCenter__c":""}');
        System.debug(req.getBody());  
        HttpResponse res = SC_Utils.sendRequest(req);
        
        if(res.getStatusCode() == 200 || res.getStatusCode() == 201) {
            Map<String, Object> m = (Map<String, Object>) JSON.deserializeUntyped(res.getBody().replace('id', '"id"').replace('sapEnvironment', '"sapEnvironment"').replace('created', '"created"'));
            String responseId = m.get('id').toString();
            System.debug('m: '+m);
            System.debug('responseId: '+responseId);
            return responseId;
        } else {
            System.debug('ProductConsumed transfer failed. Got HTTP status code: ' + res.getStatusCode());
            System.debug(res.getBody());
            String errorBody = '';
            try{
                errorBody = getErrorMessageFromSapResponse(res.getBody());
                System.debug('First error message: ' + errorBody);
                
            } catch(Exception e){ 
                System.debug('Error parsing error message: ' + e.getMessage());
            }
            AuraHandledException ahe = new AuraHandledException('ProductConsumed transfer failed. Got HTTP status code: ' + res.getStatusCode() + ' with Error Message: ' + errorBody);
            ahe.setMessage('ProductConsumed transfer failed. Got HTTP status code: ' + res.getStatusCode() + ' with Error Message: ' + errorBody);
            throw ahe;
        }
    }

    // Germany-only placeholder. Duplicate for payload divergence without affecting BeNeLux.
    public static String transferProductsConsumedDE(Id pcId, Id workOrderId, String serviceOrderId, Id serviceAppointmentId){
        return transferProductsConsumed(pcId, workOrderId, serviceOrderId, serviceAppointmentId);
    }

    /**
     * Sends a pre-built Product Request JSON payload to SAP.
     * The payload is expected to be a complete JSON string produced by SC_ProductRequestToCPI.
     * @param payload JSON string
     * @return true on success, otherwise throws AuraHandledException
     */
    public static String transferProductRequest(String payload){
        System.debug('transferProductRequest payload: ' + payload);
        if(String.isBlank(payload)){
            return null;
        }

        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:SAP_Services/http/sf/productrequest');
        req.setMethod('POST');
        req.setBody(payload);
        System.debug(req.getBody());
        Http http = new Http();
        HttpResponse res = http.send(req);
        System.debug(res);
        String safeBody = res.getBody().replaceAll('([\\{,])\\s*([a-zA-Z0-9_]+)\\s*:', '$1\"$2\":');
        if(res.getStatusCode() == 200 || res.getStatusCode() == 201) {
            Map<String, Object> m = (Map<String, Object>) JSON.deserializeUntyped(safeBody);
            String sapId = (String)m.get('id');
            String sapEnvironment = (String)m.get('sapEnvironment');
            Boolean created = Boolean.valueOf(m.get('created'));
            return sapId;
            //TODO: Test the parsing and returning of the ID returned from SAP
        } else {
            System.debug('ProductRequest transfer failed. Got HTTP status code: ' + res.getStatusCode());
            System.debug(res.getBody()); 
            String errorBody = '';
            try{
                errorBody = getErrorMessageFromSapResponse(res.getBody());
                System.debug('First error message: ' + errorBody);
            } catch(Exception e){ 
                System.debug('Error parsing error message: ' + e.getMessage());
            }
            AuraHandledException ahe = new AuraHandledException('ProductRequest transfer failed. Got HTTP status code: ' + res.getStatusCode() + ' with Error Message: ' + errorBody);
            ahe.setMessage('ProductRequest transfer failed. Got HTTP status code: ' + res.getStatusCode() + ' with Error Message: ' + errorBody);
            throw ahe;
        }
    }

    public static String transferServiceAppointment(Id saId, String sapWorkOrder){
        System.debug('Entered transferServiceAppointment');
        ServiceAppointment rec = [SELECT Id, AccountId, ContactId, ActualDuration, ActualStartTime, ActualEndTime, Address, AppointmentNumber, Description, Duration, DurationType, EarliestStartTime, FSL__IsMultiDay__c, ParentRecordId, ParentRecordType, SchedStartTime, SchedEndTime, ServiceTerritoryId, WorkTypeId FROM ServiceAppointment WHERE Id =: saId];
        WorkOrder wo = [SELECT SC_ServiceType__c, SC_SAPPlant_Formula__c, SC_SAPServiceOrder__c, SC_SumTravelDistance__c,SC_WorkType_LampExchange__c, SC_SumWorkTime__c, SC_ServiceStartDate__c, SC_ServiceEndDate__c, SC_SumTravelTime__c, SC_Fixed_travel_fee__c, QuantitySmallPartsFlatRate__c FROM WorkOrder WHERE WorkOrder.Id =: rec.ParentRecordId];
        
        String serviceCrew = 'NL_DUMMY';
        if(wo.SC_SAPPlant_Formula__c == '6710'){
            serviceCrew = 'DE_DUMMY';
        }
        String serviceType = wo.SC_ServiceType__c;
        // if(wo.SC_WorkType_LampExchange__c){
        //     serviceType = 'Lampreplace'; //TODO SKERDI: Remove this if condition (Add as part of JKHYP-26)
        // }
        System.debug('serviceCrew: '+serviceCrew);
        System.debug('wo.SC_SAPPlant_Formula__c: '+wo.SC_SAPPlant_Formula__c);

        SapApi_Serviceconfirmation.RequestDto request = new SapApi_Serviceconfirmation.RequestDto();
        request.RequestType = 'APPOINTMENT';
        request.Id = rec.Id;
        
        request.AccountId = rec.AccountId;
        request.ContactId = rec.ContactId;
        request.ActualDuration = wo.SC_SumWorkTime__c +'';
        request.ActualStart = wo.SC_ServiceStartDate__c +'';
        request.ActualEnd = wo.SC_ServiceEndDate__c +'';
        request.Address = rec.Address +'';
        request.AppointmentNumber = rec.AppointmentNumber;
        request.Description = rec.Description;
        request.Duration = rec.Duration +'';
        request.DurationType = rec.DurationType;
        request.EarliestStartTime = rec.EarliestStartTime +'';
        request.FSL_IsMultiDay_c = rec.FSL__IsMultiDay__c;
        request.ParentRecordId = rec.ParentRecordId;
        request.ServiceCrewId = serviceCrew;
        request.SAPServiceOrder_c = sapWorkOrder;
        request.ServiceType_c = serviceType;
        request.Distance = wo.SC_SumTravelDistance__c +'';
        request.ActualTravelTime = wo.SC_SumTravelTime__c+'';
        request.ParentRecordType = rec.ParentRecordType;
        request.SchedStartTime = rec.SchedStartTime+'';
        request.SchedEndTime = rec.SchedEndTime+'';
        request.ServiceTerritoryId = rec.ServiceTerritoryId;
        request.WorkTypeId = rec.WorkTypeId;
        request.SC_Fixed_travel_fee_c = wo.SC_Fixed_travel_fee__c;
        request.QuantitySmallPartsFlatRate = wo.QuantitySmallPartsFlatRate__c?.toString();
        request.Project_c = '';
        request.CostCenter_c = '';
        request.ActivityType_c = '';

        try {
            SapApi_Serviceconfirmation.ResponseDto response = SapApi_Serviceconfirmation.send(request);
            System.debug('transfer ServiceAppointment: '+ response.id);
            return response?.id;

        } catch (Exception ex)
        {
            System.debug('ServiceAppointment transfer failed.');
            System.debug(ex);
            String errorMessage = 'ServiceAppointment transfer failed. Error Message: ' + ex.getMessage();
            AuraHandledException ahe = new AuraHandledException(errorMessage);
            ahe.setMessage(errorMessage);
            throw ahe;
        }


        // HttpRequest req = new HttpRequest();
        // req.setEndpoint('callout:SAP_Services/http/sf/serviceconfirmation');
        // req.setMethod('POST');
        // req.setBody('{"RequestType":"APPOINTMENT","Id":"'+rec.Id+'","AccountId":"'+rec.AccountId+'","ContactId":"'+rec.ContactId+'","ActualDuration":"'+wo.SC_SumWorkTime__c+'","ActualStart":"'+wo.SC_ServiceStartDate__c+'","ActualEnd":"'+wo.SC_ServiceEndDate__c+'","Address":"'+rec.Address+'","AppointmentNumber":"'+rec.AppointmentNumber+'","Description":"'+rec.Description+'","Duration":"'+rec.Duration+'","DurationType":"'+rec.DurationType+'","EarliestStartTime":"'+rec.EarliestStartTime+'","FSL__IsMultiDay__c":'+rec.FSL__IsMultiDay__c+',"ParentRecordId":"'+rec.ParentRecordId+'","ServiceCrewId":"'+serviceCrew+'","SAPServiceOrder__c":"'+sapWorkOrder+'","ServiceType__c":"'+serviceType+'","Distance":"'+wo.SC_SumTravelDistance__c+'","ActualTravelTime":"'+wo.SC_SumTravelTime__c+'","ParentRecordType":"'+rec.ParentRecordType+'","SchedStartTime":"'+rec.SchedStartTime+'","SchedEndTime":"'+rec.SchedEndTime+'","ServiceTerritoryId":"'+rec.ServiceTerritoryId+'","WorkTypeId":"'+rec.WorkTypeId+'","SC_Fixed_travel_fee__c":"'+wo.SC_Fixed_travel_fee__c+'"}');
        
        // HttpResponse res = SC_Utils.sendRequest(req);

        // if(res.getStatusCode() == 200 || res.getStatusCode() == 201) {
        //     Map<String, Object> m = (Map<String, Object>) JSON.deserializeUntyped(res.getBody().replace('id', '"id"').replace('sapEnvironment', '"sapEnvironment"').replace('created', '"created"'));
        //     String responseId = m.get('id').toString();
        //     System.debug('transfer ServiceAppointment: '+responseId);
        // } else {
        //     System.debug('ServiceAppointment transfer failed. Got HTTP status code: ' + res.getStatusCode());
        //     String errorBody = getErrorMessageFromSapResponse(res.getBody());
        //     System.debug(errorBody);
        //     String errorMessage = 'ServiceAppointment transfer failed. Got HTTP status code: ' + res.getStatusCode() + ' with Error Message: ' + errorBody;
        //     AuraHandledException ahe = new AuraHandledException(errorMessage);
        //     ahe.setMessage(errorMessage);
        //     throw ahe;
        // }
    }

    // Germany-only placeholder. Duplicate for payload divergence without affecting BeNeLux.
    public static String transferServiceAppointmentDE(Id saId, String sapWorkOrder){
        return transferServiceAppointment(saId, sapWorkOrder);
    }

    @future (callout=true)
    public static void transferContact(Id contactId, String operation){
        System.debug('contactId: '+contactId);
        System.debug('operation: '+operation);
        if(contactId != null && operation != null){
            HttpRequest req = new HttpRequest();
            Contact ct = [SELECT Id, FirstName, LastName, Salutation, Name, OtherStreet, OtherCity, OtherState, OtherPostalCode, OtherCountry, OtherAddress, Phone, Fax, Email, MobilePhone, HomePhone, OtherPhone, SC_Title__c, IsActive__c, SAP_Relevant__c, SapIntegrationId__c, SC_Department__c, SC_PartnerID__c, SC_Language__c, Description, Birthdate, Department, AccountId, SC_Acc_SAP_Integration_Id__c FROM Contact WHERE Id =: contactId LIMIT 1]; 
            
            req.setEndpoint('callout:SAP_Services/http/sf/contact?SapIntegrationId__c='+ct.SapIntegrationId__c);

            if(operation == 'update' && ct.SapIntegrationId__c != null){
                req.setMethod('PATCH');
            } else if(operation == 'delete' && ct.SapIntegrationId__c != null){
                req.setMethod('DELETE');
            } else {
                req.setMethod('POST');
                req.setEndpoint('callout:SAP_Services/http/sf/contact');
            }
            List<String> fieldsToSend = new List<String>{
                'FirstName',
                'LastName',
                'Salutation',
                'SC_Title__c',
                'Email',
                'Phone',
                'MobilePhone',
                'AccountId',
                'OtherStreet',
                'OtherCity',
                'Description',
                'Birthdate',
                'SC_Acc_SAP_Integration_Id__c',
                'SC_Department__c',
                'SC_Language__c'
            };

            if(operation == 'update' || operation == 'insert'){
                req.setBody(SC_Utils.getFieldsToSend(ct, fieldsToSend, null));
            }
            System.debug('method: '+req.getMethod());
            System.debug('endpoint: '+req.getEndpoint());
            System.debug('body: '+req.getBody());
            HttpResponse res = SC_Utils.sendRequest(req);

            System.debug(res.getBody());

            if(res.getStatusCode() == 200 || res.getStatusCode() == 201 || res.getStatusCode() == 204) {
                String responseId = parseSapIdFromResponse(res.getBody());
                System.debug('responseId: '+responseId);
                if(responseId != null){
                    ct.SapIntegrationId__c = responseId;
                    if(Test.isRunningTest() && ct.Id != null){
                        ct.SapIntegrationId__c = ct.Id;
                    }
                    update ct;
                }
            } else {
                System.debug('Contact transfer failed. Got HTTP status code: ' + res.getStatusCode());
                System.debug(res.getBody());  
            }
        }
    }

    @future (callout=true)
    public static void transferAsset(String assBody, String serialNo){
        if(assBody == null || serialNo == null){
            return;
        } else {
            HttpRequest req = new HttpRequest();
            req.setEndpoint('callout:SAP_Services/http/sf/asset?EquipmentId='+serialNo);
            req.setMethod('PATCH');
            req.setBody(assBody);
            HttpResponse res = SC_Utils.sendRequest(req);
            if(res.getStatusCode() == 200 || res.getStatusCode() == 201) {
                System.debug('Asset install successful!');
            }else {
                System.debug('Asset install failed. Got HTTP status code: ' + res.getStatusCode());
                System.debug('assBody that failed : '+assBody);
                System.debug('es.getBody()'+res.getBody());  
        
            }
        }
    }

    public static String getErrorMessageFromSapResponse(String jsonBody){
        String firstErrorMsg = null;
        try{
            Map<String,Object> jsonResponse = (Map<String,Object>) JSON.deserializeUntyped(jsonBody);
            List<Object> details = (List<Object>) jsonResponse.get('errordetail');
            if(details != null && !details.isEmpty()) {
                Map<String,Object> firstError = (Map<String,Object>)details[0];
                firstErrorMsg = (String)firstError.get('message');
            }
        } catch(Exception e){
            System.debug('Error parsing error message in getErrorMessageFromSapResponse: ' + e.getMessage());
        }
        return firstErrorMsg;
    }

    private static String parseSapIdFromResponse(String responseBody) {
        if(String.isBlank(responseBody)) {
            return null;
        }
        try {
            String safeBody = responseBody
                .replace('id:', '"id":')
                .replace('sapEnvironment:', '"sapEnvironment":')
                .replace('created:', '"created":');
            Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(safeBody);
            Object idValue = parsed.get('id');
            return idValue != null ? String.valueOf(idValue) : null;
        } catch(Exception ex) {
            System.debug('parseSapIdFromResponse failed: ' + ex.getMessage());
            return null;
        }
    }

    private static Boolean parseMissingMaterialFromResponse(String responseBody) {
        if(String.isBlank(responseBody)) {
            return null;
        }
        try {
            Pattern missingMaterialPattern = Pattern.compile('(?i)MissingMaterial\\s*:\\s*"?([^",}\\s]+)"?');
            Matcher matcher = missingMaterialPattern.matcher(responseBody);
            if(matcher.find()) {
                String rawValue = matcher.group(1);
                if(!String.isBlank(rawValue)) {
                    return rawValue.trim().toLowerCase() == 'true';
                }
            }
        } catch(Exception ex) {
            System.debug('parseMissingMaterialFromResponse failed: ' + ex.getMessage());
        }
        return null;
    }

}