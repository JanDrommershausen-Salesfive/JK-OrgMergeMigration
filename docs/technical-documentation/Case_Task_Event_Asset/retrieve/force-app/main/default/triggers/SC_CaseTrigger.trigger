/**
 * @description       : 
 * @author            : ChangeMeIn@UserSettingsUnder.SFDoc
 * @group             : 
 * @last modified on  : 09-25-2024
 * @last modified by  : ChangeMeIn@UserSettingsUnder.SFDoc
**/
trigger SC_CaseTrigger on Case (before insert, before update, before delete, after insert, after update, after delete) {
    new SC_CaseTriggerHandler().run();
}