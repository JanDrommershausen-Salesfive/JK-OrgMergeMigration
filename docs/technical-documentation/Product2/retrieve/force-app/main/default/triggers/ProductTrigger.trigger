trigger ProductTrigger on Product2 (before insert, after insert, before update, after update) {
    new ProductTriggerHandler().run();
}