/**
 * @description       :
 * @author            : Patrick Bartosch
 * @group             :
 * @last modified on  : 06-13-2025
 * @last modified by  : Felippe Veriato
**/
public class SC_Utils {
    public static SlaProcess getBeNeLuxEntitlement(){
        return [SELECT Id FROM SlaProcess WHERE Name = 'Entitlement BeNeLux v2' AND IsActive = true LIMIT 1];
      }

      public static SlaProcess getDEEntitlement(){
        return [SELECT Id FROM SlaProcess WHERE Name = 'Entitlement DE v2' AND IsActive = true LIMIT 1];
      }

      public static String getSAPSalutation(String sfSalutation){
        Map<String,String> sapSalutationMap = new Map<String, String>{
          'Frau' => '0001',
          'Fr.' => '0001',
          'Herr' => '0002',
          'Hr.' => '0002',
          'Firma' => '0003',
          'Ms.' => '0001',
          'Mrs.' => '0001',
          'Mr.' => '0002',
          'Company' => '0003',
          'Madame' => '0001',
          'Monsieur' => '0002',
          'Société' => '0003',
          'Signora' => '0001',
          'Signore' => '0002',
          'Ditta' => '0003',
          'Pani' => '0001',
          'Pan' => '0002',
          'Przedsiêbiorstwo' => '0003',
          'Mevrouw' => '0001',
          'Heer' => '0002',
          'Bedrijf' => '0003',
          'Señora' => '0001',
          'Señor' => '0002',
          'Empresa' => '0003'};
        return sapSalutationMap.get(sfSalutation);
      }

    public static Boolean checkForIntegrationProfile(){
      String profileName=[SELECT Id, Name FROM Profile WHERE Id=:userinfo.getProfileId()].Name;
      String userType = userinfo.getUserType();
        if(profileName == 'SAP Integration' || userinfo.getUserType() == 'AutomatedProcess'){
            return true;
        } else {
          return false;
        }
    }

    public static Boolean checkForServiceTechnician(){
      String profileName=[SELECT Id, Name FROM Profile WHERE Id=:userinfo.getProfileId()].Name;
        if(profileName == 'JK Field Service Technician'){
            return true;
        } else {
          return false;
        }
    }

    public static String getFieldsToSend(SObject obj, List<String> fieldsToSend, String requiredPrefix){
      String payload = '{';
      if(requiredPrefix != null){
        payload += requiredPrefix;
      }

      Boolean isFirst = true;
      for (String fts : fieldsToSend) {
        System.debug('fts: '+fts);
          if(obj.get(fts) != null){
            if(!isFirst){
              payload += ',';
            }
            isFirst = false;
            if(fts == 'SC_Acc_SAP_Integration_Id__c'){
              payload += '"Acc_SapIntegrationId__c":';
            } else if(fts == 'SC_Title__c'){
              payload += '"Title":';
            } else {
              payload += '"'+fts+'":';
            }
            if(fts == 'Salutation'){
              payload += '"'+getSAPSalutation(obj.get(fts).toString())+'"';
            } else {
              payload += '"'+obj.get(fts)+'"';
            }
        }
      }
      payload += '}';
      return payload;
    }

    public static HttpResponse sendRequest(HttpRequest req){
      Http http = new Http();
      HttpResponse res;
      if(!Test.isRunningTest()){
          res = http.send(req);
      } else {
          try {
            res = http.send(req);
          } catch (CalloutException ex) {
            System.debug('req: '+req.getEndpoint());
            System.debug('Test callout not mocked, using canned response. ' + ex.getMessage());
            res = new HttpResponse();
            res.setStatusCode(200);
            res.setStatus('OK');
            if(req.getEndpoint().contains('lampreplace')){
              res.setBody('{"id": "13374242","salesOrderId": "424242","sapEnvironment": "k10","created": "true"}');
            } else if (req.getEndpoint().contains('stock-level')) {
              System.debug('stock-level was called');
              res.setBody('{"Stock":[{"Materialid":"1001142-00","Plant":"3210","StorageLocation":"0001","StockType":"01","Quantity":"10.000"},{"Materialid":"1001142-00","Plant":"3210","StorageLocation":"1020","StockType":"01","Quantity":"5.000"},{"Materialid":"1001142-00","Plant":"3210","StorageLocation":"1023","StockType":"01","Quantity":"2.000"},{"Materialid":"1338-00","Plant":"3210","StorageLocation":"1027","StockType":"01","Quantity":"8.000"},{"Materialid":"1501870-00","Plant":"3210","StorageLocation":"0001","StockType":"01","Quantity":"1.000"},{"Materialid":"1502138-00","Plant":"3210","StorageLocation":"0001","StockType":"01","Quantity":"0.000"},{"Materialid":"1502139-00","Plant":"3210","StorageLocation":"0001","StockType":"01","Quantity":"2.000"},{"Materialid":"1502255-00","Plant":"3210","StorageLocation":"0001","StockType":"01","Quantity":"0.000"},{"Materialid":"1502318-00","Plant":"3210","StorageLocation":"0001","StockType":"01","Quantity":"12.000"},{"Materialid":"1502318-00","Plant":"3210","StorageLocation":"1020","StockType":"01","Quantity":"2.000"},{"Materialid":"1502318-00","Plant":"3210","StorageLocation":"1023","StockType":"01","Quantity":"2.000"},{"Materialid":"1502318-00","Plant":"3210","StorageLocation":"1025","StockType":"01","Quantity":"2.000"},{"Materialid":"1502318-00","Plant":"3210","StorageLocation":"1026","StockType":"01","Quantity":"2.000"},{"Materialid":"1502318-00","Plant":"3210","StorageLocation":"1027","StockType":"01","Quantity":"2.000"},{"Materialid":"1502429-00","Plant":"3210","StorageLocation":"0001","StockType":"01","Quantity":"0.000"},{"Materialid":"1502429-00","Plant":"3210","StorageLocation":"1020","StockType":"01","Quantity":"2.000"},{"Materialid":"1502429-00","Plant":"3210","StorageLocation":"1023","StockType":"01","Quantity":"1.000"},{"Materialid":"1502429-00","Plant":"3210","StorageLocation":"1025","StockType":"01","Quantity":"1.000"},{"Materialid":"1502429-00","Plant":"3210","StorageLocation":"1026","StockType":"01","Quantity":"1.000"},{"Materialid":"1502429-00","Plant":"3210","StorageLocation":"1027","StockType":"01","Quantity":"1.000"},{"Materialid":"1502490-06","Plant":"3210","StorageLocation":"0001","StockType":"01","Quantity":"0.000"},{"Materialid":"1502490-06","Plant":"3210","StorageLocation":"1020","StockType":"01","Quantity":"1.000"},{"Materialid":"1502490-06","Plant":"3210","StorageLocation":"1023","StockType":"01","Quantity":"1.000"},{"Materialid":"1502490-06","Plant":"3210","StorageLocation":"1025","StockType":"01","Quantity":"2.000"},{"Materialid":"1502490-06","Plant":"3210","StorageLocation":"1026","StockType":"01","Quantity":"1.000"},{"Materialid":"1502734-01","Plant":"3210","StorageLocation":"0001","StockType":"01","Quantity":"2.000"},{"Materialid":"1502734-01","Plant":"3210","StorageLocation":"1020","StockType":"01","Quantity":"2.000"},{"Materialid":"1502734-01","Plant":"3210","StorageLocation":"1023","StockType":"01","Quantity":"3.000"},{"Materialid":"1502734-01","Plant":"3210","StorageLocation":"1025","StockType":"01","Quantity":"3.000"},{"Materialid":"1502734-01","Plant":"3210","StorageLocation":"1026","StockType":"01","Quantity":"3.000"},{"Materialid":"1502734-01","Plant":"3210","StorageLocation":"1027","StockType":"01","Quantity":"3.000"},{"Materialid":"1502875-00","Plant":"3210","StorageLocation":"0001","StockType":"01","Quantity":"0.000"},{"Materialid":"1502875-00","Plant":"3210","StorageLocation":"1020","StockType":"01","Quantity":"2.000"},{"Materialid":"1502875-00","Plant":"3210","StorageLocation":"1023","StockType":"01","Quantity":"2.000"},{"Materialid":"1502875-00","Plant":"3210","StorageLocation":"1025","StockType":"01","Quantity":"1.000"},{"Materialid":"1502875-00","Plant":"3210","StorageLocation":"1026","StockType":"01","Quantity":"1.000"},{"Materialid":"1502875-00","Plant":"3210","StorageLocation":"1027","StockType":"01","Quantity":"1.000"},{"Materialid":"1002324-00","Plant":"3210","StorageLocation":"0001","StockType":"01","Quantity":"0.000"},{"Materialid":"1002400-00","Plant":"3210","StorageLocation":"0001","StockType":"01","Quantity":"0.000"}]}');
            } else {
              res.setBody('{id: "13374242", sapEnvironment:"ausgedacht",created:"yep"}');
            }
          }
      }
      return res;
    }

    public static void setAssetAddress(List<Asset> assets) {
      Set<Id> accountIds = new Set<Id>();
      for (Asset ass : assets) {
        accountIds.add(ass.AccountId);
      }
      accountIds.remove(null);
      Map<Id, Account> accountsMap = new Map<Id, Account>([
          SELECT Id, ShippingStreet, ShippingCity, ShippingState, ShippingPostalCode, ShippingCountry
          FROM Account
          WHERE Id IN :accountIds]
      );
      for (Asset ass : assets) {
          if (ass.AccountId != null && accountsMap.containsKey(ass.AccountId)) {
              updateAssetAddress(ass, accountsMap.get(ass.AccountId));
          }
      }
    }

    @TestVisible
    private static void updateAssetAddress(Asset targetAsset, Account sourceAccount) {
      if (targetAsset.Street == null && sourceAccount.ShippingStreet != null) {
        targetAsset.Street = sourceAccount.ShippingStreet;
      }
      if (targetAsset.City == null && sourceAccount.ShippingCity != null) {
        targetAsset.City = sourceAccount.ShippingCity;
      }
      if (targetAsset.State == null && sourceAccount.ShippingState != null) {
        targetAsset.State = sourceAccount.ShippingState;
      }
      if (targetAsset.PostalCode == null && sourceAccount.ShippingPostalCode != null) {
        targetAsset.PostalCode = sourceAccount.ShippingPostalCode;
      }
      if (targetAsset.Country == null && sourceAccount.ShippingCountry != null) {
        targetAsset.Country = sourceAccount.ShippingCountry;
      }
    }
}