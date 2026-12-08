/**
 * @description       : 
 * @author            : Manuel Ulowetz
 * @group             : 
 * @last modified on  : 04-01-2025
 * @last modified by  : Manuel Ulowetz
**/
public class SC_AssetTriggerHandler extends TriggerHandler{
  private List<Asset> newRecords;
  private List<Asset> oldRecords;
  private Map<Id, Asset> newRecordsMap;
  private Map<Id, Asset> oldRecordsMap;

  public SC_AssetTriggerHandler(){
    super();
    this.newRecords = Trigger.new;
    this.oldRecords = Trigger.old;
    this.newRecordsMap = (Map<Id, Asset>) Trigger.newMap;
    this.oldRecordsMap = (Map<Id, Asset>) Trigger.oldMap;
  }
  
  public override void beforeUpdate() {
    SC_AssetToCPI.processAccountIdChange(this.newRecords, this.oldRecordsMap);
    SC_AssetToCPI.processMeasuringPointTimeFrame(this.newRecords, this.oldRecordsMap);

  }

  public override void beforeInsert() {
    SC_AssetToCPI.processAccountIdChange(this.newRecords,null);
  }

  public override void afterUpdate() {
    if(!System.isFuture()){
      SC_AssetToCPI.processRequest(this.newRecords,this.oldRecordsMap);
    }
  }

}