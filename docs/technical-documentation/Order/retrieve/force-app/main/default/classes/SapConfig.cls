/**
 * @description       :
 * @author            : Simonas Balčius
 * @group             :
 * @last modified on  : 10-14-2024
 * @last modified by  : Simonas Balčius
**/
public without sharing class SapConfig {

    private static SapConfig instance;

    public static SapConfig getInstance() {
        if (instance == null) {
            instance = new SapConfig();
        }
        return instance;
    }

    @SuppressWarnings('PMD.EmptyStatementBlock')
    private SapConfig() { }

    public String getEnvironment() {
        return SAP_Config__c.getInstance().Environment__c;
    }

    public String getServicesEndpoint() {
        return 'callout:SAP_Services';
    }
}