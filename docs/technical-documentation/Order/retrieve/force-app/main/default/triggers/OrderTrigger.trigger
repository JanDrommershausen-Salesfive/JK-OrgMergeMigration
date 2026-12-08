/**
 * @description       :
 * @author            : sba
 * @group             :
 * @last modified on  : 10-14-2024
 * @last modified by  : sba
**/
trigger OrderTrigger on Order (before insert, before update, before delete, after insert, after update, after delete) {
    new OrderTriggerHandler().run();
}