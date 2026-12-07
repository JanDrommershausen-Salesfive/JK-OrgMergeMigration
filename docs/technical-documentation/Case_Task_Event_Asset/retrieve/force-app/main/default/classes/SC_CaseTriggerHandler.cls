/**
 * @description       : 
 * @author            : Manuel Ulowetz
 * @group             : 
 * @last modified on  : 10-29-2024
 * @last modified by  : Patrick Bartosch
**/
public class SC_CaseTriggerHandler extends TriggerHandler{
  private List<Case> newRecords;
  private List<Case> oldRecords;
  private Map<Id, Case> newRecordsMap;
  private Map<Id, Case> oldRecordsMap;

  public SC_CaseTriggerHandler(){
    super();
    this.newRecords = Trigger.new;
    this.oldRecords = Trigger.old;
    this.newRecordsMap = (Map<Id, Case>) Trigger.newMap;
    this.oldRecordsMap = (Map<Id, Case>) Trigger.oldMap;
  }

  public override void beforeInsert() {
    this.setEntitlement();
  }

  public override void beforeUpdate() {
    this.setEntitlement();
  }

  /* add overrides for other contexts */

  private void setEntitlement(){
    Set<Id> contactIds = new Set<Id>();
	  Set<Id> acctIds = new Set<Id>();
	  for (Case c : this.newRecords) {
      contactIds.add(c.ContactId);
      acctIds.add(c.AccountId);
	  }
    
    List <EntitlementContact> entlContacts = 
                [SELECT e.EntitlementId,e.ContactId
                FROM EntitlementContact e
                WHERE e.ContactId IN :contactIds 
                AND e.Entitlement.StartDate <= Today];
	if(entlContacts.isEmpty()==false){
		for(Case c : this.newRecords){
			if(c.EntitlementId == null && c.ContactId != null){
				for(EntitlementContact ec:entlContacts){
					if(ec.ContactId==c.ContactId){
						c.EntitlementId = ec.EntitlementId;
						break;
					}
				} 
			}
		} 
	} else{
		List <Entitlement> entls = [SELECT e.StartDate, e.Id, e.AccountId
				FROM Entitlement e
				WHERE e.AccountId IN :acctIds
				AND e.StartDate <= Today];
		if(entls.isEmpty()==false){
			for(Case c : this.newRecords){
				if(c.EntitlementId == null && c.AccountId != null){
					for(Entitlement e:entls){
						if(e.AccountId==c.AccountId){
							c.EntitlementId = e.Id;
							break;
						}
					} 
				}
			} 
		}
	}
  }
}