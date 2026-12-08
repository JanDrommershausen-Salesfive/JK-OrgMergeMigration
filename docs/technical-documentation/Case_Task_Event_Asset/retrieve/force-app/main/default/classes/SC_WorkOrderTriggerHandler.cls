/**
 * @description       : 
 * @author            : Manuel Ulowetz
 * @group             : 
 * @last modified on  : 06-22-2026
 * @last modified by  : Skerdilaid Gjoni (skerdilaid.gjoni@lhind.dlh.de)
**/
public with sharing class SC_WorkOrderTriggerHandler extends TriggerHandler{
	public static Boolean skipMaterialPlanningSync = false;
	public static Boolean skipConsumedGoodsSync = false;
	private List<WorkOrder> newRecords;
	private List<WorkOrder> oldRecords;
	private Map<Id, WorkOrder> newRecordsMap;
	private Map<Id, WorkOrder> oldRecordsMap;

	public SC_WorkOrderTriggerHandler(){
		super();
		this.newRecords = Trigger.new;
		this.oldRecords = Trigger.old;
		this.newRecordsMap = (Map<Id, WorkOrder>) Trigger.newMap;
		this.oldRecordsMap = (Map<Id, WorkOrder>) Trigger.oldMap;
	}

	public override void beforeInsert() {
		this.checkWarrantyStatus();
		this.populateOriginalAccountTechnicalLocation();
		this.populateFirstExecutedTimestamp();
	}

	public override void beforeUpdate() {
		this.checkWarrantyStatus();
		this.populateFirstExecutedTimestamp();
	}

	public override void afterInsert() {
		this.enqueueSapCreateForDeRow();
		this.enqueueConsumedGoodsTransferForFirstExecution();
	}

	public override void afterUpdate() {
		this.enqueueSapCreateForDeRowAfterServicePartnerAssignment();
		this.createProductTransfersForConfirmedWorkOrders();
		this.enqueueConsumedGoodsTransferForFirstExecution();
	}

	/* add overrides for other contexts */

	public void checkWarrantyStatus(){
		List<WorkOrder> workOrdersToUpdate = new List<WorkOrder>();
		Set<Id> assetIds = new Set<Id>();
		for(WorkOrder wo : this.newRecords){
			Boolean toCalculateOnInsert = Trigger.isInsert && wo.AssetId != null;
			Boolean toCalculateOnUpdate = Trigger.isUpdate && this.oldRecordsMap != null && wo.AssetId != this.oldRecordsMap.get(wo.Id).AssetId && wo.SC_ServiceType__c == null;
			if (wo.AssetId != null && (toCalculateOnInsert || toCalculateOnUpdate)) {
				workOrdersToUpdate.add(wo);
				assetIds.add(wo.AssetId);
			}
		}
		if(!workOrdersToUpdate.isEmpty()){
			Map<Id, Asset> relatedAssets = new Map<Id, Asset>([SELECT Id, Warranty_Active__c FROM Asset WHERE Id IN :assetIds]);
			for(WorkOrder wo : workOrdersToUpdate){
				if(relatedAssets.containsKey(wo.AssetId) && relatedAssets.get(wo.AssetId).Warranty_Active__c){
					wo.SC_ServiceType__c = SC_Constants.WORK_ORDER_SERVICE_TYPE_WARRANTY;
				} else {
					wo.SC_ServiceType__c = SC_Constants.WORK_ORDER_SERVICE_TYPE_REGULAR;
				}
			}
		}
	}

	private void enqueueSapCreateForDeRow() {
		if(this.newRecords == null || this.newRecords.isEmpty()) {
			return;
		}
		Id deRowRecordTypeId = Schema.SObjectType.WorkOrder.getRecordTypeInfosByDeveloperName().get('DE_RoW').getRecordTypeId();
		List<Id> workOrderIds = new List<Id>();
		for(WorkOrder wo : this.newRecords) {
			if(wo.RecordTypeId == deRowRecordTypeId
				&& wo.Status == 'New'
				&& wo.SC_Service_Partner__c != null
				&& String.isBlank(wo.SC_SAPServiceOrder__c)) {
				workOrderIds.add(wo.Id);
			}
		}
		if(!workOrderIds.isEmpty()) {
			System.enqueueJob(new SC_WorkOrderSapSyncJob(workOrderIds, SC_WorkOrderSapSyncJob.OP_CREATE));
		}
	}

	private void populateOriginalAccountTechnicalLocation() {
		if(this.newRecords == null || this.newRecords.isEmpty()) {
			return;
		}

		Set<Id> accountIds = new Set<Id>();
		for(WorkOrder wo : this.newRecords) {
			if(wo.AccountId != null && String.isBlank(wo.SC_Original_Account_Technical_Location__c)) {
				accountIds.add(wo.AccountId);
			}
		}
		if(accountIds.isEmpty()) {
			return;
		}

		Map<Id, Account> accountsById = new Map<Id, Account>([
			SELECT Id, SC_Technical_Location__c
			FROM Account
			WHERE Id IN :accountIds
		]);
		for(WorkOrder wo : this.newRecords) {
			Account accountRecord = accountsById.get(wo.AccountId);
			if(accountRecord != null) {
				wo.SC_Original_Account_Technical_Location__c = accountRecord.SC_Technical_Location__c;
			}
		}
	}

	private void enqueueSapCreateForDeRowAfterServicePartnerAssignment() {
		if(this.newRecords == null || this.newRecords.isEmpty() || this.oldRecordsMap == null) {
			return;
		}
		Id deRowRecordTypeId = Schema.SObjectType.WorkOrder.getRecordTypeInfosByDeveloperName().get('DE_RoW').getRecordTypeId();
		List<Id> workOrderIds = new List<Id>();
		for(WorkOrder wo : this.newRecords) {
			WorkOrder oldWo = this.oldRecordsMap.get(wo.Id);
			if(oldWo == null) {
				continue;
			}
			if(wo.RecordTypeId == deRowRecordTypeId
				&& wo.Status == 'New'
				&& oldWo.SC_Service_Partner__c == null
				&& wo.SC_Service_Partner__c != null
				&& String.isBlank(wo.SC_SAPServiceOrder__c)) {
				workOrderIds.add(wo.Id);
			}
		}
		if(!workOrderIds.isEmpty()) {
			System.enqueueJob(new SC_WorkOrderSapSyncJob(workOrderIds, SC_WorkOrderSapSyncJob.OP_CREATE));
		}
	}

	private void createProductTransfersForConfirmedWorkOrders() {
		if(this.newRecords == null || this.newRecords.isEmpty() || this.oldRecordsMap == null) {
			return;
		}
		Set<Id> workOrderIds = new Set<Id>();
		for(WorkOrder wo : this.newRecords) {
			WorkOrder oldWo = this.oldRecordsMap.get(wo.Id);
			if(oldWo == null) {
				continue;
			}
			if(wo.SC_MaterialConfirmed__c == true && oldWo.SC_MaterialConfirmed__c != true) {
				workOrderIds.add(wo.Id);
			}
		}
		if(!workOrderIds.isEmpty()) {
			SC_WorkOrderProductTransferService.createForConfirmedWorkOrders(workOrderIds);
		}
	}

	private void populateFirstExecutedTimestamp() {
		if(this.newRecords == null || this.newRecords.isEmpty()) {
			return;
		}
		Id deRowRecordTypeId = Schema.SObjectType.WorkOrder.getRecordTypeInfosByDeveloperName().get('DE_RoW').getRecordTypeId();
		for(WorkOrder wo : this.newRecords) {
			if(wo.RecordTypeId != deRowRecordTypeId
				|| wo.Status != 'Executed'
				|| wo.SC_First_Executed_Status_Timestamp__c != null) {
				continue;
			}

			WorkOrder oldWo = this.oldRecordsMap != null ? this.oldRecordsMap.get(wo.Id) : null;
			Boolean isInsertAsExecuted = Trigger.isInsert;
			Boolean changedToExecuted = oldWo != null
				&& oldWo.Status != 'Executed'
				&& oldWo.SC_First_Executed_Status_Timestamp__c == null;
			if(isInsertAsExecuted || changedToExecuted) {
				wo.SC_First_Executed_Status_Timestamp__c = System.now();
			}
		}
	}

	private void enqueueConsumedGoodsTransferForFirstExecution() {
		if(skipConsumedGoodsSync) {
			return;
		}
		if(this.newRecords == null || this.newRecords.isEmpty()) {
			return;
		}
		Id deRowRecordTypeId = Schema.SObjectType.WorkOrder.getRecordTypeInfosByDeveloperName().get('DE_RoW').getRecordTypeId();
		List<Id> workOrderIds = new List<Id>();
		for(WorkOrder wo : this.newRecords) {
			if(wo.RecordTypeId != deRowRecordTypeId
				|| wo.SC_First_Executed_Status_Timestamp__c == null
				|| wo.SC_ProductsConsumed_Transferred_to_SAP__c == true) {
				continue;
			}

			WorkOrder oldWo = this.oldRecordsMap != null ? this.oldRecordsMap.get(wo.Id) : null;
			Boolean stampedOnInsert = Trigger.isInsert;
			Boolean stampedOnUpdate = oldWo != null && oldWo.SC_First_Executed_Status_Timestamp__c == null;
			if(stampedOnInsert || stampedOnUpdate) {
				workOrderIds.add(wo.Id);
			}
		}
		if(!workOrderIds.isEmpty()) {
			System.enqueueJob(new SC_WorkOrderConsumedGoodsSyncJob(workOrderIds));
		}
	}

}