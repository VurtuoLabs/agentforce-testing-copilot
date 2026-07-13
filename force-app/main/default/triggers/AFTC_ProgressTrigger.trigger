trigger AFTC_ProgressTrigger on AFTC_Progress__e (after insert) {
    AFTC_ProgressTriggerHandler.handleAfterInsert(Trigger.new);
}
