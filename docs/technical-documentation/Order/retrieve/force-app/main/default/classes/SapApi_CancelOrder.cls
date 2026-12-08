/**
 * @description       :
 * @author            : Simonas Balčius
 * @group             :
 * @last modified on  : 08-26-2125
 * @last modified by  : Simonas Balčius
**/
@SuppressWarnings('PMD.FieldNamingConventions')
public inherited sharing class SapApi_CancelOrder extends SapApi.Patch {

    public enum ChangeReasonCode {
        CANCEL_CUSTOMER_REQUEST,
        CANCEL_PAYMENT_FAILED,
        CANCEL_DUPLICATE_ORDER,
        CUSTOMER_UPDATE,
        INTERNAL_CORRECTION
    }

    public enum OperationCode {
        CANCEL_ORDER,
        CANCEL_ITEM,
        UPDATE_QUANTITY
    }

    public static ResponseDto send(Order anOrder) {
        return (ResponseDto) new SapApi_CancelOrder().sendHttpRequest(
            new RequestDto(
                new OrderDto(anOrder)
            )
        );
    }

    public SapApi_CancelOrder() {
        this.setRequestRemoveNullValues(true);
    }

    protected override String getClassName() {
        return SapApi_CancelOrder.class.getName();
    }

    @TestVisible
    protected override String getEndpoint() {
        return super.getEndpoint() + '/http/sf/salesorder';
    }

    protected override String formatRequestJson(String requestJson) {
        return requestJson.replace('SAP_Id_c', 'SAP_Id__c');
    }

    protected override Type getResponseType() {
        return ResponseDto.class;
    }

    @TestVisible
    private class RequestDto {
        private String Environment;
        private OrderDto order;

        @TestVisible
        private RequestDto(OrderDto order) {
            this.setEnvironment(SapConfig.getInstance().getEnvironment());
            this.order = order;
        }
        private RequestDto setEnvironment(String environment) {
            this.Environment = environment;
            return this;
        }
    }

    public class ResponseDto {
        public String id;
        public String sapEnvironmnet;
        public String created;
    }

    public class OrderDto {
        public String SAP_Id_c;
        public String orderNumber;
        public String orderUUID;
        public String requestedBy = 'Customer';
        public String requestedAt;
        public ChangeReason changeReason = new ChangeReasonCustomerRequest();
        public Operation[] operations = new List<Operation> {
            new OperationCancelOrder()
        };

        public OrderDto(Order anOrder) {
            this.orderUUID = anOrder.Id;
            this.orderNumber = anOrder.OrderReferenceNumber;
            this.SAP_Id_c = anOrder.SAP_Id__c;
            this.requestedAt = this.formatDate(System.now());
        }

        @TestVisible
        private String formatDate(Date value) {
            return formatDate((Datetime)value);
        }

        @TestVisible
        private String formatDate(Datetime value) {
            return value?.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'') ?? '';
        }
    }

    public abstract class ChangeReason {
        public String code;
        public String message;
        public ChangeReason(ChangeReasonCode code, String message) {
            this.code = code.name();
            this.message = message;
        }
    }

    public class ChangeReasonCustomerRequest extends ChangeReason {
        public ChangeReasonCustomerRequest() {
            super(ChangeReasonCode.CANCEL_CUSTOMER_REQUEST, 'Cancellation reason by customer');
        }
    }

    public abstract class Operation {
        public String op;
        public String itemId = '';
        public String quantity = '';
        public Operation(OperationCode operation) {
            this.op = operation.name();
        }
        public Operation(OperationCode operation, String itemId, Integer quantity) {
            this(operation);
            this.itemId = itemId;
            this.quantity = String.valueOf(quantity);
        }
    }

    public class OperationCancelOrder extends Operation {
        public OperationCancelOrder() {
            super(OperationCode.CANCEL_ORDER);
        }
    }

}