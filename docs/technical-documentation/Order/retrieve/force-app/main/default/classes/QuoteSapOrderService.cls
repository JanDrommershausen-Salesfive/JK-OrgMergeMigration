/**
 * "Create Order in SAP" for one quote, in two calls (the button calls them one after the other):
 *
 *   reserve(quoteId)  call 1, no callout: checks, locks the quote row (FOR UPDATE) and, if no order exists or is under way, writes
 *                     SAP_Order_Date__c = now and SAP_Order_Status__c = 'Sending'. The date is the guard against a second order.
 *   send(quoteId)     call 2, the callout: needs the reservation, builds the order, sends it and writes the outcome in ONE write block.
 *
 * Safety rule (a duplicate or wrong real SAP order is the costly failure):
 *   - the date is reset to null only when it is certain that no order exists: a blocker found before anything was sent, or SAP
 *     provably refused the order (QuoteSapOrderErrors.classify = REFUSED, a whitelist);
 *   - every other outcome is UNKNOWN (timeout, unreadable answer, gateway error, a 2xx answer without an order number): the date stays,
 *     the status is Error and the message tells the user to check in SAP. A quote with the date set, or in status 'Sending', is never reserved again.
 *   - if SAP created the order but the quote cannot be saved, the message carries the order number and says not to send again.
 *
 * Security: with sharing, queries in user mode, writes checked with Security.stripInaccessible (a failure names the fields). The lock
 * query is user mode too (WITH USER_MODE FOR UPDATE works). Never throws for expected problems: the Result carries the message.
 * SapApi_* classes are not ours and not modified.
 */
public with sharing class QuoteSapOrderService {

    public static final String PERMISSION_NAME = 'Create_Order_In_SAP';
    /** Result.outcome: what the caller may conclude about SAP */
    public static final String OUTCOME_SUCCESS = 'SUCCESS';     // SAP created the order and the quote was saved
    public static final String OUTCOME_REFUSED = 'REFUSED';     // SAP provably refused: no order exists
    public static final String OUTCOME_NOT_SENT = 'NOT_SENT';   // stopped before the callout: no order exists
    public static final String OUTCOME_UNKNOWN = 'UNKNOWN';     // an order may exist (or exists but is not saved): check in SAP
    /** a reservation older than this is not trusted by send(): reserve and send run seconds apart, so older means something went wrong in between */
    @TestVisible
    private static final Long MAX_RESERVATION_AGE_MS = 120000L;
    public static final String STATUS_SENDING = 'Sending', STATUS_SUCCESS = 'Success', STATUS_ERROR = 'Error';

    /** lets tests run without the custom permission */
    @TestVisible
    private static Boolean skipPermissionCheck = false;

    /** length of Quote.SAP_Order_Result__c (long text area maximum) */
    private static final Integer RESPONSE_MAX_LENGTH = 131072;

    public class Result {
        @AuraEnabled public Boolean success = false;
        /** STATUS_*; as stored in Quote.SAP_Order_Status__c where the quote was written */
        @AuraEnabled public String status;
        @AuraEnabled public String orderNumber;
        @AuraEnabled public String message;
        /** on failure: what the user can do about it (QuoteSapSimulateErrors.ACTION_*) */
        @AuraEnabled public String errorAction;
        /** on failure: reference the user quotes to the service desk (quote Id + time) */
        @AuraEnabled public String reference;
        /** OUTCOME_*; set on every path. Only UNKNOWN means "check in SAP first". */
        @AuraEnabled public String outcome;
    }

    /** the checks of the card (no callout, no DML); Phase.VALIDATE */
    public List<QuoteSapSimulateService.Issue> validate(Id quoteId) {
        if (!permitted()) {
            return new List<QuoteSapSimulateService.Issue>{ new QuoteSapSimulateService.Issue(QuoteSapSimulateService.SEVERITY_BLOCKER, 'NOT_ALLOWED',
                deniedText(), QuoteSapSimulateErrors.ACTION_SERVICE_DESK, null) };
        }
        try {
            QuoteSapOrderContext ctx = new QuoteSapOrderContext(quoteId, QuoteSapOrderContext.Phase.VALIDATE);
            ctx.load();
            return ctx.issues;
        } catch (QuoteSapSimulateErrors.AbortException e) {
            return new List<QuoteSapSimulateService.Issue>{ QuoteSapSimulateErrors.blockerOf(e) };
        } catch (Exception e) {
            return new List<QuoteSapSimulateService.Issue>{ QuoteSapSimulateErrors.blockerOf(QuoteSapSimulateErrors.explain(e)) };
        }
    }

    // ---- call 1 ----

    /** checks and reserves the quote; no callout. The quote is only changed when the result is a success. */
    public Result reserve(Id quoteId) {
        if (!permitted()) {
            return denied();
        }
        try {
            QuoteSapOrderContext ctx = new QuoteSapOrderContext(quoteId, QuoteSapOrderContext.Phase.RESERVE);
            ctx.load();
            ctx.failOnBlocker();
            Quote locked = lock(quoteId);
            // under the lock: a date, any 'Sending' (half-finished reservation), an order number or Success all mean an order exists or may exist
            // (checked before the status: an ordered quote must say "already sent", not "not accepted")
            if (locked.SAP_Order_Date__c != null || locked.SAP_Order_Status__c == STATUS_SENDING || locked.SAP_Order_Status__c == STATUS_SUCCESS
                    || !String.isBlank(locked.SAP_Order_Number__c)) {
                throw new QuoteSapSimulateErrors.AbortException(QuoteSapSimulateErrors.ACTION_CHECK, QuoteSapOrderContext.alreadySentText(locked));
            }
            if (locked.Status != QuoteSapOrderContext.STATUS_ACCEPTED) {
                throw new QuoteSapSimulateErrors.AbortException(QuoteSapSimulateErrors.ACTION_FIX, 'The quote is not accepted any more (status "' + locked.Status + '"), so no order was created.');
            }
            writeQuote(new Quote(Id = quoteId, SAP_Order_Date__c = System.now(), SAP_Order_Status__c = STATUS_SENDING,
                SAP_Order_Message__c = null, SAP_Order_Number__c = null, SAP_Order_Result__c = null));
            Result r = new Result();
            r.success = true;
            r.status = STATUS_SENDING;
            r.message = 'Reserved for sending to SAP.';
            r.outcome = OUTCOME_NOT_SENT;       // nothing sent yet
            return r;
        } catch (QuoteSapSimulateErrors.AbortException e) {
            return failed(quoteId, e, 'The quote was not changed.', OUTCOME_NOT_SENT);
        } catch (Exception e) {
            return failed(quoteId, QuoteSapSimulateErrors.explain(e), 'The quote was not changed.', OUTCOME_NOT_SENT);
        }
    }

    // ---- call 2 ----

    /** sends the reserved quote to SAP and writes the outcome. Never throws. Saves the buffered log entries at the end of every path. */
    public Result send(Id quoteId) {
        Result r = sendReserved(quoteId);
        flushLog();
        return r;
    }

    private Result sendReserved(Id quoteId) {
        if (!permitted()) {
            return denied();
        }
        // 1. the reservation must exist and be fresh; if not, nothing is sent and the quote is NOT touched (second call, never reserved,
        //    or a 'Sending' left behind by a failed write / rolled-back call / manual edit: then the outcome is unknown and stays visible)
        try {
            Quote locked = lock(quoteId);
            if (!String.isBlank(locked.SAP_Order_Number__c) || locked.SAP_Order_Status__c == STATUS_SUCCESS) {
                throw new QuoteSapSimulateErrors.AbortException(QuoteSapSimulateErrors.ACTION_CHECK, QuoteSapOrderContext.alreadySentText(locked));
            }
            if (locked.SAP_Order_Status__c != STATUS_SENDING) {
                throw new QuoteSapSimulateErrors.AbortException(QuoteSapSimulateErrors.ACTION_RETRY, 'The quote was not reserved for sending to SAP, so nothing was sent.');
            }
            if (locked.SAP_Order_Date__c == null || System.now().getTime() - locked.SAP_Order_Date__c.getTime() > MAX_RESERVATION_AGE_MS) {
                throw new QuoteSapSimulateErrors.AbortException(QuoteSapSimulateErrors.ACTION_CHECK, QuoteSapOrderErrors.unknownMessage(quoteId));
            }
        } catch (QuoteSapSimulateErrors.AbortException e) {
            return failed(quoteId, e, 'Nothing was sent now and the quote was not changed.', e.action == QuoteSapSimulateErrors.ACTION_RETRY ? OUTCOME_NOT_SENT : OUTCOME_UNKNOWN);
        } catch (Exception e) {
            return failed(quoteId, QuoteSapSimulateErrors.explain(e), 'The quote was not changed.', OUTCOME_NOT_SENT);
        }

        // 2. everything before the callout: a failure here means nothing was sent, so the reservation is released
        SapApi_SendOrder.OrderDto dto;
        Set<String> serviceItemIds;
        try {
            QuoteSapOrderContext ctx = new QuoteSapOrderContext(quoteId, QuoteSapOrderContext.Phase.SEND);
            ctx.load();
            ctx.failOnBlocker();
            dto = QuoteSapOrderCallout.buildDto(ctx);
            serviceItemIds = QuoteSapOrderCallout.serviceItemIds(ctx);
        } catch (QuoteSapSimulateErrors.AbortException e) {
            return releaseReservation(quoteId, e, 'Nothing was sent to SAP.');
        } catch (Exception e) {
            return releaseReservation(quoteId, QuoteSapSimulateErrors.explain(e), 'Nothing was sent to SAP.');
        }

        // 3. the callout: from here on only a provable refusal may release the reservation
        SapApi_SendOrder.ResponseDto answer;
        try {
            answer = QuoteSapOrderCallout.callSap(dto, serviceItemIds);
        } catch (Exception e) {
            if (QuoteSapOrderErrors.classify(e) == QuoteSapOrderErrors.Outcome.REFUSED) {
                return refused(quoteId, e);
            }
            return unknown(quoteId, e.getTypeName() + ': ' + QuoteSapSimulateErrors.clean(e.getMessage(), 200));
        }
        if (answer == null || String.isBlank(answer.id)) {
            return unknown(quoteId, 'SAP answered without an order number');
        }
        return succeeded(quoteId, answer);
    }

    // ---- outcomes of send ----

    private Result succeeded(Id quoteId, SapApi_SendOrder.ResponseDto answer) {
        String message = ('Order created in SAP: ' + answer.id + '.').abbreviate(QuoteSapSimulateErrors.MESSAGE_MAX_LENGTH);
        String json = JSON.serialize(answer, true);
        try {
            // the quote moves to 'Ordered' in the same write as the order number: SAP created the order, so the quote is ordered
            writeQuote(new Quote(Id = quoteId, Status = QuoteSapOrderContext.STATUS_ORDERED, SAP_Order_Status__c = STATUS_SUCCESS, SAP_Order_Number__c = answer.id, SAP_Order_Message__c = message,
                SAP_Order_Result__c = json.length() > RESPONSE_MAX_LENGTH ? '{"truncated":true,"length":' + json.length() + '}' : json));
        } catch (Exception e) {
            // SAP created the order, the quote could not be saved: the number must reach the user
            String text = QuoteSapOrderErrors.savedFailedMessage(answer.id, quoteId).abbreviate(QuoteSapSimulateErrors.MESSAGE_MAX_LENGTH);
            log('QuoteSapOrder: SAP created order ' + answer.id + ' for quote ' + quoteId + ' but saving failed: ' + e.getMessage());
            bestEffortWrite(new Quote(Id = quoteId, SAP_Order_Status__c = STATUS_ERROR, SAP_Order_Number__c = answer.id, SAP_Order_Message__c = text));
            Result r = failure(quoteId, QuoteSapSimulateErrors.ACTION_CHECK, text);
            r.orderNumber = answer.id;
            r.outcome = OUTCOME_UNKNOWN;        // the order exists but is not saved: nobody may send again
            return r;
        }
        Result r = new Result();
        r.success = true;
        r.status = STATUS_SUCCESS;
        r.orderNumber = answer.id;
        r.message = message;
        r.outcome = OUTCOME_SUCCESS;
        return r;
    }

    /** SAP provably refused: no order exists, the date is reset so the user can send again */
    private Result refused(Id quoteId, Exception e) {
        String text = QuoteSapOrderErrors.refusedMessage(e).abbreviate(QuoteSapSimulateErrors.MESSAGE_MAX_LENGTH);
        log('QuoteSapOrder: SAP refused the order of quote ' + quoteId + ': ' + QuoteSapSimulateErrors.clean(e.getMessage(), 300));
        Result r = failure(quoteId, QuoteSapSimulateErrors.explain(e).action, text);
        r.outcome = OUTCOME_REFUSED;
        if (!tryWrite(new Quote(Id = quoteId, SAP_Order_Date__c = null, SAP_Order_Status__c = STATUS_ERROR, SAP_Order_Message__c = text))) {
            // the reset failed: do not leave 'Sending' behind; the date stays, so the quote is locked until someone looks at it
            bestEffortWrite(new Quote(Id = quoteId, SAP_Order_Status__c = STATUS_ERROR, SAP_Order_Message__c = text));
            r.message = (text + ' The quote could not be updated and stays reserved: please contact the Service Desk.').abbreviate(QuoteSapSimulateErrors.MESSAGE_MAX_LENGTH);
        }
        return r;
    }

    /** the outcome is not known: the date stays set, so the quote cannot be sent again before someone has checked SAP */
    private Result unknown(Id quoteId, String technical) {
        String text = QuoteSapOrderErrors.unknownMessage(quoteId).abbreviate(QuoteSapSimulateErrors.MESSAGE_MAX_LENGTH);
        log('QuoteSapOrder: UNKNOWN outcome for quote ' + quoteId + ': ' + technical);
        Result r = failure(quoteId, QuoteSapSimulateErrors.ACTION_CHECK, text);
        r.outcome = OUTCOME_UNKNOWN;
        bestEffortWrite(new Quote(Id = quoteId, SAP_Order_Status__c = STATUS_ERROR, SAP_Order_Message__c = text));
        return r;
    }

    /** a blocker or an error before the callout: nothing was sent, so the date is reset */
    private Result releaseReservation(Id quoteId, QuoteSapSimulateErrors.AbortException e, String note) {
        Result r = failed(quoteId, e, note, OUTCOME_NOT_SENT);
        if (!tryWrite(new Quote(Id = quoteId, SAP_Order_Date__c = null, SAP_Order_Status__c = STATUS_ERROR, SAP_Order_Message__c = r.message))) {
            // the reset failed: do not leave 'Sending' behind; the date stays, so the quote is locked until someone looks at it
            bestEffortWrite(new Quote(Id = quoteId, SAP_Order_Status__c = STATUS_ERROR, SAP_Order_Message__c = r.message));
            r.message = (r.message + ' The quote could not be updated and stays reserved: please contact the Service Desk.').abbreviate(QuoteSapSimulateErrors.MESSAGE_MAX_LENGTH);
        }
        return r;
    }

    // ---- helpers ----

    private static Boolean permitted() {
        return skipPermissionCheck || FeatureManagement.checkPermission(PERMISSION_NAME);
    }

    private static String deniedText() {
        return 'You are not allowed to create orders in SAP.';
    }

    private static Result denied() {
        Result r = new Result();
        r.status = STATUS_ERROR;
        r.errorAction = QuoteSapSimulateErrors.ACTION_SERVICE_DESK;
        r.outcome = OUTCOME_NOT_SENT;
        r.message = deniedText();
        return r;
    }

    /** row lock for the rest of the transaction (concurrent reserve/send calls wait here); user mode, so the user needs read access */
    private static Quote lock(Id quoteId) {
        List<Quote> rows = [
            SELECT Id, Status, SAP_Order_Date__c, SAP_Order_Number__c, SAP_Order_Status__c
            FROM Quote WHERE Id = :quoteId WITH USER_MODE FOR UPDATE
        ];
        if (rows.isEmpty()) {
            throw new QuoteSapSimulateErrors.AbortException(QuoteSapSimulateErrors.ACTION_SERVICE_DESK, 'The quote was not found or you cannot see it.');
        }
        return rows[0];
    }

    /** the only way this class changes the quote: fails (naming the fields) instead of silently dropping what the user may not write */
    private static void writeQuote(Quote values) {
        SObjectAccessDecision decision = Security.stripInaccessible(AccessType.UPDATABLE, new List<Quote>{ values });
        if (!decision.getRemovedFields().isEmpty()) {
            Set<String> names = new Set<String>();
            for (Set<String> fields : decision.getRemovedFields().values()) {
                names.addAll(fields);
            }
            throw new QuoteSapSimulateErrors.AbortException(QuoteSapSimulateErrors.ACTION_SERVICE_DESK,
                'You do not have permission to change the quote fields needed for the order: ' + String.join(new List<String>(names), ', ') + '.');
        }
        try {
            update decision.getRecords();
        } catch (DmlException e) {
            String dml = e.getMessage() ?? '';
            if (dml.contains('UNABLE_TO_LOCK_ROW') || dml.contains('ENTITY_IS_LOCKED')) {
                throw new QuoteSapSimulateErrors.AbortException(QuoteSapSimulateErrors.ACTION_RETRY, 'The quote is currently locked (someone else or an approval is working on it).', QuoteSapSimulateErrors.clean(dml, 150));
            }
            if (dml.contains('FIELD_CUSTOM_VALIDATION_EXCEPTION')) {
                throw new QuoteSapSimulateErrors.AbortException(QuoteSapSimulateErrors.ACTION_CHECK, 'A validation rule stopped saving the quote: "' + QuoteSapSimulateErrors.clean(e.getDmlMessage(0), 200) + '".');
            }
            throw new QuoteSapSimulateErrors.AbortException(QuoteSapSimulateErrors.ACTION_SERVICE_DESK, 'The quote could not be saved.', QuoteSapSimulateErrors.clean(dml, 200));
        }
    }

    private static Boolean tryWrite(Quote values) {
        try {
            writeQuote(values);
            return true;
        } catch (Exception e) {
            log('QuoteSapOrder: quote ' + values.Id + ' could not be updated: ' + e.getMessage());
            return false;
        }
    }

    /** records what can be recorded (silently dropping fields the user may not write); the Result is returned either way */
    private static void bestEffortWrite(Quote values) {
        try {
            update Security.stripInaccessible(AccessType.UPDATABLE, new List<Quote>{ values }).getRecords();
        } catch (Exception e) {
            log('QuoteSapOrder: quote ' + values.Id + ' could not be updated: ' + e.getMessage());
        }
    }

    /** the success path never calls log(): save the entries SapApi buffered for the callout (after the callout and the writes); never throws */
    private static void flushLog() {
        try {
            Logger.saveLog();
        } catch (Exception ignored) {
            System.debug(LoggingLevel.WARN, 'QuoteSapOrder: log not saved: ' + ignored.getMessage());
        }
    }

    /** support has to find the technical cause behind a report; never throws, no request data is logged */
    private static void log(String text) {
        try {
            Logger.error(text);
            Logger.saveLog();
        } catch (Exception ignored) {
            System.debug(LoggingLevel.ERROR, text);
        }
    }

    private static Result failure(Id quoteId, String action, String message) {
        Result r = new Result();
        r.status = STATUS_ERROR;
        r.errorAction = action ?? QuoteSapSimulateErrors.ACTION_SERVICE_DESK;
        r.reference = quoteId + ' ' + System.now().formatGmt('yyyy-MM-dd HH:mm') + ' UTC';
        r.message = message.abbreviate(QuoteSapSimulateErrors.MESSAGE_MAX_LENGTH);
        return r;
    }

    /** failed Result of an expected problem: what happened, note, advice by action, technical detail last (as QuoteSapSimulateErrors.fail) */
    private static Result failed(Id quoteId, QuoteSapSimulateErrors.AbortException e, String note, String outcome) {
        String action = e.action ?? QuoteSapSimulateErrors.ACTION_SERVICE_DESK;
        String ref = quoteId + ' ' + System.now().formatGmt('yyyy-MM-dd HH:mm') + ' UTC';
        String advice;
        if (action == QuoteSapSimulateErrors.ACTION_RETRY) {
            advice = ' Please try again in a few minutes. If it still fails after 3 tries, contact the Service Desk (ref ' + ref + ').';
        } else if (action == QuoteSapSimulateErrors.ACTION_CHECK) {
            advice = ' Please check the quote data and, if you cannot find the cause, contact the Service Desk (ref ' + ref + ').';
        } else if (action == QuoteSapSimulateErrors.ACTION_FIX) {
            advice = '';
        } else {
            advice = ' You cannot fix this yourself: please contact the Service Desk (ref ' + ref + ').';
        }
        log('QuoteSapOrder failed [' + action + '] quote ' + quoteId + ': ' + e.getMessage() + (String.isBlank(e.detail) ? '' : ' | ' + e.detail));
        Result r = failure(quoteId, action, e.getMessage() + ' ' + note + advice + (String.isBlank(e.detail) ? '' : ' [Details: ' + e.detail + ']'));
        r.outcome = outcome;
        return r;
    }
}