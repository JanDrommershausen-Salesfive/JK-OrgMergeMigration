/**
 * @description       :
 * @author            : Patrick Bartosch
 * @group             :
 * @last modified on  : 04-01-2025
 * @last modified by  : Manuel Ulowetz
 *
 * 1.0
 * 1.1 starting refactoring
 **/

public class SC_AssetToCPI {
  //01-04-2025 ulm changed in a discussion with F. Veriato ->
  //if accountid changes the adress change should be always performed
  public static void processAccountIdChange(
    List<Asset> assList,
    Map<Id, Asset> oldAssMap
  ) {
    List<Id> lstAccountId = new List<Id>();
    for (Asset ass : assList) {
      lstAccountId.add(ass.AccountId);
    }

    Map<Id, Account> mapAccount = new Map<Id, Account>(
      [
        SELECT
          ShippingStreet,
          ShippingCity,
          ShippingState,
          ShippingPostalCode,
          ShippingCountry,
          Name
        FROM Account
        WHERE Id IN :lstAccountId
      ]
    );

    for (Asset ass : assList) {
      if (
        oldAssMap == null ||
        ass.AccountId != oldAssMap.get(ass.Id).AccountId
      ) {
        syncAssetAddress(mapAccount.get(ass.AccountId), ass);
      }
    }
  }

  //14-08-2025 Alesia added this method for measuring point timeframe which is needed for operation hours request ->
  public static void processMeasuringPointTimeFrame(
    List<Asset> assList,
    Map<Id, Asset> oldAssMap
  ) {
    for (Asset ass : assList) {
      Boolean isInsert = oldAssMap == null;
      Boolean measuringPointChanged = false;
      Boolean operatingHoursChanged = false;

      if (isInsert) {
        measuringPointChanged = ass.SC_SAPMeasuringPointId__c != null;
        operatingHoursChanged = ass.SC_OperatingHours__c != null;
      } else {
        Asset oldAss = oldAssMap.get(ass.Id);

        measuringPointChanged =
          ass.SC_SAPMeasuringPointId__c != oldAss.SC_SAPMeasuringPointId__c;

        operatingHoursChanged =
          ass.SC_OperatingHours__c != oldAss.SC_OperatingHours__c &&
          ass.SC_OperatingHours__c != null;
      }

      if (measuringPointChanged || operatingHoursChanged) {
        ass.MeasuringDateTime__c = System.now();
      }
    }
  }

  @AuraEnabled(cacheable=false)
  public static void processRequest(
    List<Asset> assList,
    Map<Id, Asset> oldAssMap
  ) {
    List<Asset> addressChangeRequestAssets = new List<Asset>();

    if (SC_Utils.checkForIntegrationProfile()) {
      return;
    }

    for (Asset ass : assList) {
      Asset oldAsset = oldAssMap != null ? oldAssMap.get(ass.Id) : null;

      Boolean accountChangeRequired = false;
      Boolean parentChangeRequired = false;
      Boolean operatingHoursChanged = false;

      Boolean isInsert = oldAsset == null;

      if (isInsert) {
        operatingHoursChanged = ass.SC_OperatingHours__c != null;
      } else {
        accountChangeRequired =
          oldAsset.AccountId != ass.AccountId &&
          oldAsset.AccountId != null &&
          ass.AccountId != null;

        parentChangeRequired = oldAsset.ParentId != ass.ParentId;

        operatingHoursChanged =
          oldAsset.SC_OperatingHours__c != ass.SC_OperatingHours__c &&
          ass.SC_OperatingHours__c != null;
      }
      //   Asset oldAsset = oldAssMap != null ? oldAssMap.get(ass.Id) : null;

      //   Boolean accountChangeRequired = false;
      //   Boolean parentChangeRequired = false;
      //   Boolean operatingHoursChanged = false;

      //   if (oldAsset != null) {
      //     accountChangeRequired =
      //       oldAsset.AccountId != ass.AccountId &&
      //       oldAsset.AccountId != null &&
      //       ass.AccountId != null;

      //     parentChangeRequired = oldAsset.ParentId != ass.ParentId;

      //     operatingHoursChanged =
      //       oldAsset.SC_OperatingHours__c != ass.SC_OperatingHours__c &&
      //       ass.SC_OperatingHours__c != null;
      //   }

      Account oldParentAcc;
      Account newParentAcc;
      Asset oldParentAss;
      Asset newParentAss;

      if (oldAsset != null && oldAsset.AccountId != null) {
        List<Account> oldAccList = [
          SELECT SapIntegrationId__c, SC_Technical_Location__c
          FROM Account
          WHERE Id = :oldAsset.AccountId
          LIMIT 1
        ];

        if (!oldAccList.isEmpty()) {
          oldParentAcc = oldAccList[0];
        }
      }

      if (ass.AccountId != null) {
        List<Account> newAccList = [
          SELECT SapIntegrationId__c, SC_Technical_Location__c
          FROM Account
          WHERE Id = :ass.AccountId
          LIMIT 1
        ];

        if (!newAccList.isEmpty()) {
          newParentAcc = newAccList[0];
        }
      }

      if (oldAsset != null && oldAsset.ParentId != null) {
        List<Asset> oldParentList = [
          SELECT SapIntegrationId__c
          FROM Asset
          WHERE Id = :oldAsset.ParentId
          LIMIT 1
        ];

        if (!oldParentList.isEmpty()) {
          oldParentAss = oldParentList[0];
        }
      }

      if (ass.ParentId != null) {
        List<Asset> newParentList = [
          SELECT SapIntegrationId__c
          FROM Asset
          WHERE Id = :ass.ParentId
          LIMIT 1
        ];

        if (!newParentList.isEmpty()) {
          newParentAss = newParentList[0];
        }
      }

      if (accountChangeRequired) {
        String dismantleBody =
          '{"RequestType":"DISMANTLETP",' +
          '"Account":"' +
          safeString(oldParentAcc?.SapIntegrationId__c) +
          '",' +
          '"Parent":"' +
          safeString(oldParentAss?.SapIntegrationId__c) +
          '",' +
          '"ExternalIdentifier":"' +
          safeString(oldAsset?.SapIntegrationId__c) +
          '",' +
          '"Date":"' +
          String.valueOf(Date.today()) +
          '",' +
          '"SC_WarrantyTerms__c":"' +
          safeString(oldAsset?.SC_WarrantyTerms__c) +
          '",' +
          '"WarrantyEndDate__c":"' +
          safeString(oldAsset?.WarrantyEndDate__c) +
          '",' +
          '"SC_Technical_Location__c":"' +
          safeString(oldParentAcc?.SC_Technical_Location__c) +
          '"' +
          '}';

        SC_SAPTransfer.transferAsset(dismantleBody, ass.SerialNumber);

        String installBody =
          '{"RequestType":"INSTALL",' +
          '"Account":"' +
          safeString(newParentAcc?.SapIntegrationId__c) +
          '",' +
          '"Parent":"' +
          safeString(newParentAss?.SapIntegrationId__c) +
          '",' +
          '"ExternalIdentifier":"' +
          safeString(ass.SapIntegrationId__c) +
          '",' +
          '"Date":"' +
          String.valueOf(Date.today()) +
          '",' +
          '"SC_WarrantyTerms__c":"' +
          safeString(ass.SC_WarrantyTerms__c) +
          '",' +
          '"WarrantyEndDate__c":"' +
          safeString(ass.WarrantyEndDate__c) +
          '",' +
          '"SC_Technical_Location__c":"' +
          safeString(newParentAcc?.SC_Technical_Location__c) +
          '"' +
          '}';

        SC_SAPTransfer.transferAsset(installBody, ass.SerialNumber);
        continue;
      }

      if (operatingHoursChanged) {
        WorkOrder wo;

        List<WorkOrder> woList = [
          SELECT SC_SAPServiceOrder__c, AssetId
          FROM WorkOrder
          WHERE AssetId = :ass.Id
          ORDER BY CreatedDate DESC
          LIMIT 1
        ];

        if (!woList.isEmpty()) {
          wo = woList[0];
        }

        if (
          ass.MeasuringDateTime__c != null &&
          ass.SC_SAPMeasuringPointId__c != null &&
          ass.SC_OperatingHours__c != null
        ) {
          String measuringDate = ass.MeasuringDateTime__c.format('yyyyMMdd');
          String measuringTime = ass.MeasuringDateTime__c.format('HHmmss');
          String orderId = wo != null
            ? safeString(wo.SC_SAPServiceOrder__c)
            : '';
          String measuringPoint = safeString(ass.SC_SAPMeasuringPointId__c);
          String operatingHours = String.valueOf(
            ass.SC_OperatingHours__c.intValue()
          );

          String changeHoursBody =
            '{"RequestType":"CHANGEHOURS",' +
            '"ExternalIdentifier":"' +
            safeString(ass.SerialNumber) +
            '",' +
            '"SerialNumber":"' +
            safeString(ass.SerialNumber) +
            '",' +
            '"SAPWorkOrderId":"' +
            orderId +
            '",' +
            '"SC_SAPMeasuringPointId__c":"' +
            measuringPoint +
            '",' +
            '"MeasuringDate":"' +
            measuringDate +
            '",' +
            '"MeasuringTime":"' +
            measuringTime +
            '",' +
            '"SC_OperatingHours__c":"' +
            operatingHours +
            '"' +
            '}';

          System.debug('CHANGEHOURS requestBody = ' + changeHoursBody);
          SC_SAPTransfer.transferAsset(changeHoursBody, ass.SerialNumber);
        } else {
          System.debug(
            'CHANGEHOURS skipped because required data is missing. ' +
              'MeasuringDateTime__c=' +
              ass.MeasuringDateTime__c +
              ', SC_SAPMeasuringPointId__c=' +
              ass.SC_SAPMeasuringPointId__c +
              ', SC_OperatingHours__c=' +
              ass.SC_OperatingHours__c
          );
        }

        continue;
      }

      if (parentChangeRequired) {
        String dismantleBody =
          '{"RequestType":"DISMANTLEEQ",' +
          '"Account":"' +
          safeString(oldParentAcc?.SapIntegrationId__c) +
          '",' +
          '"Parent":"' +
          safeString(oldParentAss?.SapIntegrationId__c) +
          '",' +
          '"ExternalIdentifier":"' +
          safeString(oldAsset?.SapIntegrationId__c) +
          '",' +
          '"Date":"' +
          String.valueOf(Date.today()) +
          '",' +
          '"SC_WarrantyTerms__c":"' +
          safeString(oldAsset?.SC_WarrantyTerms__c) +
          '",' +
          '"WarrantyEndDate__c":"' +
          safeString(oldAsset?.WarrantyEndDate__c) +
          '",' +
          '"SC_Technical_Location__c":"' +
          safeString(oldParentAcc?.SC_Technical_Location__c) +
          '"' +
          '}';

        SC_SAPTransfer.transferAsset(dismantleBody, ass.SerialNumber);

        String installBody =
          '{"RequestType":"INSTALL",' +
          '"Account":"' +
          safeString(newParentAcc?.SapIntegrationId__c) +
          '",' +
          '"Parent":"' +
          safeString(newParentAss?.SapIntegrationId__c) +
          '",' +
          '"ExternalIdentifier":"' +
          safeString(ass.SapIntegrationId__c) +
          '",' +
          '"Date":"' +
          String.valueOf(Date.today()) +
          '",' +
          '"SC_WarrantyTerms__c":"' +
          safeString(ass.SC_WarrantyTerms__c) +
          '",' +
          '"WarrantyEndDate__c":"' +
          safeString(ass.WarrantyEndDate__c) +
          '",' +
          '"SC_Technical_Location__c":"' +
          safeString(newParentAcc?.SC_Technical_Location__c) +
          '"' +
          '}';

        SC_SAPTransfer.transferAsset(installBody, ass.SerialNumber);
        continue;
      }

      String changedataBody =
        '{"RequestType":"CHANGEDATA",' +
        '"Name":"' +
        safeString(ass.Name) +
        '",' +
        '"SerialNumber":"' +
        safeString(ass.SerialNumber) +
        '",' +
        '"InstallDate":"' +
        safeString(ass.InstallDate) +
        '",' +
        '"ExternalIdentifier":"' +
        safeString(ass.SerialNumber) +
        '",' +
        '"Status":"' +
        safeString(ass.Status) +
        '",' +
        '"SC_WarrantyTerms__c":"' +
        safeString(ass.SC_WarrantyTerms__c) +
        '",' +
        '"WarrantyEndDate__c":"' +
        safeString(ass.WarrantyEndDate__c) +
        '",' +
        '"SC_CabinNo__c":"' +
        safeString(ass.SC_CabinNo__c) +
        '"' +
        '}';

      SC_SAPTransfer.transferAsset(changedataBody, ass.SerialNumber);

      if (oldAsset != null && addressChangedManually(ass, oldAssMap)) {
        addressChangeRequestAssets.add(ass);
      }
    }

    createAddressChangeCases(addressChangeRequestAssets);
  }
  // @AuraEnabled(cacheable=false)
  // public static void processRequest(List<Asset> assList, Map<Id, Asset> oldAssMap)
  // {
  //     List<Asset> addressChangeRequestAssets = new List<Asset>();

  //     if(SC_Utils.checkForIntegrationProfile()){
  //         return;
  //     }
  //     for(Asset ass : assList){
  //         Boolean accountChangeRequired = false;
  //         Boolean parentChangeRequired = false;
  //         Boolean theOperatingHourseChanged = false;
  //         if( oldAssMap != null &&
  //             oldAssMap.get(ass.Id)!=null){
  //             if( (oldAssMap.get(ass.Id).AccountId != null && ass.AccountId != oldAssMap.get(ass.Id).AccountId) && ass.AccountId != null){
  //                 accountChangeRequired = true;
  //             }
  //             if( (ass.SC_OperatingHours__c != oldAssMap.get(ass.Id).SC_OperatingHours__c) && ass.SC_OperatingHours__c != null ){

  //                 System.debug('the operating hours got changed');
  //                 theOperatingHourseChanged = true;
  //             }
  //             if(oldAssMap.get(ass.Id).ParentId != null){
  //                 if(ass.ParentId == null && oldAssMap.get(ass.Id).ParentId != null){
  //                     parentChangeRequired = true;
  //                 } else if((!ass.ParentId.equals(oldAssMap.get(ass.Id).ParentId))&& ass.ParentId != null){
  //                     parentChangeRequired = true;
  //                 }
  //             }
  //         }
  //         // Special check to see if the AccountId was changed (e.g. Device was relocated to another physical location)
  //         // Account Address needs to be synced to the Asset Address, in order to enable the technicians to add missing addresses to the system
  //         System.debug('accChangeReq: '+ accountChangeRequired);
  //         System.debug('ass.AccountId:'+ass.AccountId);
  //         System.debug('ass.ParentId:'+ass.ParentId);
  //         System.debug('ass.Account.SapIntegrationId__c: '+ass.Account.SapIntegrationId__c);
  //         System.debug('parentChangeRequired: '+ parentChangeRequired);
  //         Account oldParentAcc;
  //         Account newParentAcc;
  //         Asset oldParentAss;
  //         Asset newParentAss;
  //         if(oldAssMap.get(ass.Id) != null){
  //             if(oldAssMap.get(ass.Id)?.AccountId != null){
  //                 oldParentAcc = [SELECT SapIntegrationId__c, SC_Technical_Location__c FROM Account WHERE Id =: oldAssMap.get(ass.Id).AccountId LIMIT 1];
  //             }
  //         }
  //         newParentAcc = [SELECT SapIntegrationId__c, SC_Technical_Location__c FROM Account WHERE Id =: ass.AccountId LIMIT 1];
  //         if(oldAssMap.get(ass.Id)?.ParentId != null){
  //             oldParentAss = [SELECT SapIntegrationId__c FROM Asset WHERE Id =: oldAssMap.get(ass.Id).ParentId LIMIT 1];
  //         }
  //         if(ass.ParentId != null){
  //             newParentAss = [SELECT SapIntegrationId__c FROM Asset WHERE Id =: ass.ParentId LIMIT 1];
  //         }
  //         if(accountChangeRequired){ // in order to update the desired values we have to trigger a dismantle and install the asset with the new values afterwards
  //             String assBody = '{"RequestType": "DISMANTLETP","Account": "'+oldParentAcc?.SapIntegrationId__c+'","Parent": "'+oldParentAss?.SapIntegrationId__c+'","ExternalIdentifier": "'+oldAssMap.get(ass.Id).SapIntegrationId__c+'","Date": "'+Date.today()+'","SC_WarrantyTerms__c": "'+oldAssMap.get(ass.Id).SC_WarrantyTerms__c+'","WarrantyEndDate__c": "'+oldAssMap.get(ass.Id).WarrantyEndDate__c+'","SC_Technical_Location__c":"'+oldParentAcc?.SC_Technical_Location__c+'"}';
  //             SC_SAPTransfer.transferAsset(assBody, ass.SerialNumber);
  //             // lets see if we can fire the install right afterwards...
  //             System.debug('newParentAcc?.SapIntegrationId__c: '+newParentAcc?.SapIntegrationId__c);
  //             assBody = '{"RequestType": "INSTALL", "Account": "'+newParentAcc?.SapIntegrationId__c+'","Parent": "'+newParentAss?.SapIntegrationId__c+'", "ExternalIdentifier": "'+ass.SapIntegrationId__c+'","Date": "'+Date.today()+'","SC_WarrantyTerms__c": "'+ass.SC_WarrantyTerms__c+'","WarrantyEndDate__c": "'+ass.WarrantyEndDate__c+'","SC_Technical_Location__c":"'+newParentAcc?.SC_Technical_Location__c+'"}';
  //             SC_SAPTransfer.transferAsset(assBody, ass.SerialNumber);
  //         }

  //         if (theOperatingHourseChanged) {
  //             // Dismantle request
  //             String assBody = '{"RequestType": "DISMANTLETP","Account": "'+oldParentAcc?.SapIntegrationId__c+'","Parent": "'+oldParentAss?.SapIntegrationId__c+'","ExternalIdentifier": "'+oldAssMap.get(ass.Id).SapIntegrationId__c+'","Date": "'+Date.today()+'","SC_WarrantyTerms__c": "'+oldAssMap.get(ass.Id).SC_WarrantyTerms__c+'","WarrantyEndDate__c": "'+oldAssMap.get(ass.Id).WarrantyEndDate__c+'","SC_Technical_Location__c":"'+oldParentAcc?.SC_Technical_Location__c+'"}';
  //             SC_SAPTransfer.transferAsset(assBody, ass.SerialNumber);

  //             // Try to get related WorkOrder
  //             WorkOrder wo;
  //             try {
  //                 wo = [
  //                     SELECT SC_ServiceType__c,
  //                         SC_SAPPlant_Formula__c,
  //                         SC_SAPServiceOrder__c,
  //                         SC_SumTravelDistance__c,
  //                         SC_WorkType_LampExchange__c,
  //                         SC_SumWorkTime__c,
  //                         SC_ServiceStartDate__c,
  //                         SC_ServiceEndDate__c,
  //                         SC_SumTravelTime__c,
  //                         SC_Fixed_travel_fee__c,
  //                         QuantitySmallPartsFlatRate__c,
  //                         AssetId
  //                     FROM WorkOrder
  //                     WHERE AssetId = :ass.Id
  //                     LIMIT 1
  //                 ];
  //             } catch (QueryException e) {
  //                 wo = null;
  //             }

  //             System.debug('newParentAcc?.SapIntegrationId__c: ' + newParentAcc?.SapIntegrationId__c);

  //         if(ass.MeasuringDateTime__c != null){
  //         String measuringDate = ass.MeasuringDateTime__c.format('yyyyMMdd'); // e.g. 20250730
  //         System.debug('measuringDate = ' + measuringDate);

  //         String measuringTime = ass.MeasuringDateTime__c.format('HHmmss');   // e.g. 100403
  //         System.debug('measuringTime = ' + measuringTime);

  //         // ORDERID
  //         String orderId = (wo != null ? wo.SC_SAPServiceOrder__c : '');
  //         System.debug('orderId = ' + orderId);

  //         // MeasuringPoint
  //         String measuringPoint = String.valueOf(ass.SC_SAPMeasuringPointId__c);
  //         System.debug('measuringPoint = ' + measuringPoint);

  //         // MeasuringReading
  //         String measuringReading = String.valueOf(Integer.valueOf(ass.SC_OperatingHours__c));
  //         System.debug('measuringReading = ' + measuringReading);

  //         // SerialNumber
  //         System.debug('serialNumber = ' + ass.SerialNumber);

  //         // Build assBody
  //        assBody = '{' +
  //             '"RequestType": "CHANGEHOURS", ' +
  //             '"ORDERID": "' + orderId + '", ' +
  //             '"MeasuringPoint": "' + measuringPoint + '", ' +
  //             '"MeasuringDate": "' + measuringDate + '", ' +
  //             '"MeasuringTime": "' + measuringTime + '", ' +
  //             '"MeasuringReading": "' + measuringReading + '", ' +
  //             '"DocMeasurementUnit": "H"' +
  //         '}';
  //         System.debug('requestBody = ' + assBody);

  //             SC_SAPTransfer.transferAsset(assBody, ass.SerialNumber);
  //         }
  //         }

  //         if(parentChangeRequired){ // in order to update the desired values we have to trigger a dismantle and install the asset with the new values afterwards
  //             String assBody = '{"RequestType": "DISMANTLEEQ","Account": "'+oldParentAcc?.SapIntegrationId__c+'","Parent": "'+oldParentAss?.SapIntegrationId__c+'","ExternalIdentifier": "'+oldAssMap.get(ass.Id).SapIntegrationId__c+'","Date": "'+Date.today()+'","SC_WarrantyTerms__c": "'+oldAssMap.get(ass.Id).SC_WarrantyTerms__c+'","WarrantyEndDate__c": "'+oldAssMap.get(ass.Id).WarrantyEndDate__c+'","SC_Technical_Location__c":"'+oldParentAcc?.SC_Technical_Location__c+'"}';
  //             SC_SAPTransfer.transferAsset(assBody, ass.SerialNumber);
  //             // lets see if we can fire the install right afterwards...
  //             assBody = '{"RequestType": "INSTALL", "Account": "'+newParentAcc?.SapIntegrationId__c+'","Parent": "'+newParentAss?.SapIntegrationId__c+'", "ExternalIdentifier": "'+ass.SapIntegrationId__c+'","Date": "'+Date.today()+'","SC_WarrantyTerms__c": "'+ass.SC_WarrantyTerms__c+'","WarrantyEndDate__c": "'+ass.WarrantyEndDate__c+'","SC_Technical_Location__c":"'+newParentAcc?.SC_Technical_Location__c+'"}';
  //             SC_SAPTransfer.transferAsset(assBody, ass.SerialNumber);
  //         }
  //         // send regular data update to persist changes on other fields
  //         String assetName = '';
  //         if(ass.Name != null){
  //             assetName = ass.Name;
  //         }
  //         String assetSerialNumber = '';
  //         if(ass.SerialNumber != null){
  //             assetSerialNumber = ass.SerialNumber;
  //         }
  //         String assetInstallDate = '';
  //         if(ass.InstallDate != null){
  //             assetInstallDate = ass.InstallDate.toString();
  //         }
  //         String assetStatus = '';
  //         if(ass.Status != null){
  //             assetStatus = ass.Status;
  //         }
  //         String assetSCWarrantyTerms = '';
  //         if(ass.SC_WarrantyTerms__c != null){
  //             assetSCWarrantyTerms = ass.SC_WarrantyTerms__c;
  //         }
  //         String assetWarrantyEndDate = '';
  //         if(ass.WarrantyEndDate__c != null){
  //             assetWarrantyEndDate = ass.WarrantyEndDate__c.toString();
  //         }
  //         String assetSCCabinNo = '';
  //         if(ass.SC_CabinNo__c != null){
  //             assetSCCabinNo = ass.SC_CabinNo__c;
  //         }
  //         String assBody = '{"RequestType": "CHANGEDATA","Name": "'+assetName+'","SerialNumber": "'+assetSerialNumber+'","InstallDate": "'+assetInstallDate+'","ExternalIdentifier": "'+assetSerialNumber+'","Status": "'+assetStatus+'","SC_WarrantyTerms__c": "'+assetSCWarrantyTerms+'","WarrantyEndDate__c": "'+assetWarrantyEndDate+'","SC_CabinNo__c":"'+assetSCCabinNo+'"}';
  //         SC_SAPTransfer.transferAsset(assBody, ass.SerialNumber);
  //         if( oldAssMap != null &&
  //             oldAssMap.get(ass.Id) != null){
  //             if(addressChangedManually(ass,oldAssMap)){
  //                 addressChangeRequestAssets.add(ass);
  //             }
  //             //01-04-2025 ulm changed in a discussion with F. Veriato
  //             //address change will be done always in before update trigger
  //             // if(!ass.AccountId.equals(oldAssMap.get(ass.Id).AccountId)){
  //             //     syncAssetAddress(ass.Id, ass.AccountId, ass);
  //             // }
  //         }
  //     }

  //     createAddressChangeCases(addressChangeRequestAssets);
  // }

  private static Boolean addressChangedManually(
    Asset ass,
    Map<Id, Asset> oldAssMap
  ) {
    if (
      (ass.Street != oldAssMap.get(ass.Id).Street ||
      ass.City != oldAssMap.get(ass.Id).City ||
      ass.State != oldAssMap.get(ass.Id).State ||
      ass.PostalCode != oldAssMap.get(ass.Id).PostalCode ||
      ass.Country != oldAssMap.get(ass.Id).Country) &&
      //01-04-2025 ulm changed in a discussion with F. Veriato
      //SC_Utils.checkForServiceTechnician() &&
      ass.AccountId.equals(oldAssMap.get(ass.Id).AccountId)
    ) {
      return true;
    } else {
      return false;
    }
  }

  private static void createAddressChangeCases(List<Asset> assList) {
    List<Case> recordsToInsert = new List<Case>();
    Id rtIdSupportDE = SObjectType.Case.getRecordTypeInfosByDeveloperName()
      .get('Support_DE_RoW')
      .getRecordTypeId();
    Id rtIdBenelux = SObjectType.Case.getRecordTypeInfosByDeveloperName()
      .get('Support_BeNeLux')
      .getRecordTypeId();
    Id queuIdSupportDE = [
      SELECT Id
      FROM Group
      WHERE Type = 'Queue' AND DeveloperName = 'Support_DE_RoW'
      LIMIT 1
    ]
    .Id;
    Id queueIdBenelux = [
      SELECT Id
      FROM Group
      WHERE Type = 'Queue' AND DeveloperName = 'Support_BeNeLux'
      LIMIT 1
    ]
    .Id;

    List<Id> lstAccountId = new List<Id>();
    for (Asset ass : assList) {
      lstAccountId.add(ass.AccountId);
    }

    Map<Id, Account> mapAccount = new Map<Id, Account>(
      [SELECT Id, Name FROM Account WHERE Id IN :lstAccountId]
    );

    for (Asset ass : assList) {
      Case cs = new Case();
      cs.Subject =
        'Manual Address change in SAP - ' + mapAccount.get(ass.AccountId)?.Name;
      cs.Description =
        'The Address for Asset ' +
        ass.Name +
        ' was changed by the technician, this change needs to be manually inserted into SAP.\nAsset Data:\nName: ' +
        ass.Name +
        '\nSerial Number: ' +
        ass.SapIntegrationId__c +
        '\nStreet: ' +
        ass.Street +
        ' \nCity: ' +
        ass.City +
        '\nZip: ' +
        ass.PostalCode +
        '\nState: ' +
        ass.State +
        '\nCountry: ' +
        ass.Country;
      if (ass.SC_Plant__c == '6710') {
        cs.RecordTypeId = rtIdSupportDE;
        cs.OwnerId = queuIdSupportDE;
      } else {
        cs.RecordTypeId = rtIdBenelux;
        cs.OwnerId = queueIdBenelux;
      }
      cs.AccountId = ass.AccountId;
      cs.AssetId = ass.Id;

      recordsToInsert.add(cs);
    }
    insert recordsToInsert;
  }

  private static void syncAssetAddress(Account assAcc, Asset assData) {
    assData.Street = assAcc?.ShippingStreet;
    assData.City = assAcc?.ShippingCity;
    assData.State = assAcc?.ShippingState;
    assData.PostalCode = assAcc?.ShippingPostalCode;
    assData.Country = assAcc?.ShippingCountry;
  }

  private static String safeString(Object value) {
    return value == null ? '' : String.valueOf(value);
  }
}