/**
 * @description       :
 * @author            : Simonas Balčius
 * @group             :
 * @last modified on  : 11-25-2024
 * @last modified by  : Manuel Ulowetz
**/
@SuppressWarnings('PMD.FieldNamingConventions')
public inherited sharing class SapApi_SendOrder extends SapApi.Post {

    public static ResponseDto send(OrderDto order) {
        return (ResponseDto) new SapApi_SendOrder().sendHttpRequest(
            new RequestDto(order)
        );
    }

    public SapApi_SendOrder() {
        this.setRequestRemoveNullValues(true);
    }

    protected override String getClassName() {
        return SapApi_SendOrder.class.getName();
    }

    @TestVisible
    protected override String getEndpoint() {
        return super.getEndpoint() + '/http/sf/salesorder';
    }

    protected override Integer getTimeoutInMilliseconds() {
        return 60 * 1000;
    }

    @TestVisible
    protected override String formatRequestJson(String requestJson) {
        return requestJson
            .replace('salesOrg_c', 'salesOrg__c')
            .replace('distributionChannel_c', 'distributionChannel__c')
            .replace('division_c', 'division__c')
            .replace('productId_c', 'productId__c');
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

    public class OrderDto {
        public String orderDate;
        public String salesOrg_c; // salesOrg__c in sap
        public String distributionChannel_c; // distributionChannel__c  in sap
        public String division_c; // division__c  in sap
        public String requestedDeliveryDate;
        public String paymentTerm;
        public String promotionCode;
        public String creditBalance = '0';
        public String orderDiscount = '0';
        public String orderDiscountReason;
        public String shippingType = '01';  // SAP key, 01 by default
        public string shippingCosts = '0'; // "9.90",
        public String orderNumber;
        public String orderUUID;
        public String completeDeliveryFlag;
        public String customerReferenceName;
        public String customerReferenceNumber;
        public String language;
        // US specific fields
        public String paymentCard;
        public String incoterms;
        public Boolean shippingSaturdayOption;
        public String shippingAdditionalNotes;
        public String shippingContactPhone;
        public String specialFreightServices;

        public List<OrderItemDto> items = new List<OrderItemDto>();
        public List<PartnerDto> partners = new List<PartnerDto>();

        public String paymentTokenId {
            get { return paymentTokenId; }
            set {
                if (!string.isBlank(value))
                {
                    //Required via Mail by Carsten Krumnow Montag, 25. November 2024 13:20
                    paymentTerm = 'L370';
                }
                paymentTokenId = value;
            }
        }

        public OrderDto withShippingType(String shippingType) {
            this.shippingType = shippingType;
            return this;
        }
        // AG - Sold-to-party
        public void addSoldToParty(String partnerNumber) {
            this.addNonBlankPartner('AG', partnerNumber);
        }
        // RE - Bill-to-party
        public void addBillToParty(String partnerNumber) {
            this.addNonBlankPartner('RE', partnerNumber);
        }
        // WE - Shipping partner. E.g., FedEx supplier number (Lifnr)
        public void addShippingPartner(String partnerNumber) {
            this.addNonBlankPartner('SP', partnerNumber);
        }
        // WE - Ship-to-party
        public void addShipToParty(ContactPointAddress address) {
            if (address == null) {
                return;
            }
            if (String.isNotBlank(address.SapIntegrationId__c)) {
                this.addNonBlankPartner('WE', address.SapPartnerId__c);
            } else {
                PartnerAddressDto addressDto = new PartnerAddressDto('WE', '');
                addressDto.address.name = (address.AddressFirstName + ' ' + address.AddressLastName).trim();
                addressDto.address.name2 = address.Name;
                addressDto.address.street = address.Street__c;
                addressDto.address.houseNumber = address.House_Number__c;
                addressDto.address.city = address.City;
                addressDto.address.postalCode = address.PostalCode;
                addressDto.address.region = address.State;
                addressDto.address.country = address.CountryCode;
                addressDto.address.phone = address.PhoneNumber__c;
                if (address.Parent instanceof Account && ((Account)address.Parent).BillingCountryCode == 'DE' && address.CountryCode == 'DE') {
                    addressDto.address.vatId = ((Account)address.Parent).SAP_VatId__c; // for German-German deliveries, VAT ID should be taken from the parent
                } else {
                    addressDto.address.vatId = address.SAP_VatId__c;
                }
                this.partners.add(addressDto);
            }
        }
        private void addNonBlankPartner(String partnerFunction, String partnerNumber) {
            if (String.isNotBlank(partnerFunction) && String.isNotBlank(partnerNumber)) {
                this.partners.add(new PartnerDto(partnerFunction, partnerNumber));
            }
        }
        public OrderDto withCreditBalance(Decimal creditBalance) {
            this.creditBalance = creditBalance == null ? '0' : String.valueOf(creditBalance);
            return this;
        }
    }

    public class OrderItemDto {
        public String itemId;
        public String productId_c; // productId__c
        public String qualityLevel;
        public String requestedDeliveryDate;
        public String quantity = '0';
        public String unitOfMeasure;
        public String orderItemCategory;
        public String deliveryGroupId;
        public String itemPrice = '0'; // "10.00",
        public String itemDiscountedPrice = '0'; // "9.00",
        public String itemDiscount = '0'; // "1.00",
        public String itemDiscountReason; // "GET 10% OFF"
        public String itemTotal; // total price for this line item - not divided by quantity
        public String itemDiscountTotal; // total discount for this line item - not divided by quantity
        public String itemShippingTotal;
        public String itemSalesText;
    }

    public virtual class PartnerDto {
        public String partnerFunction;
        public String partnerNumber;
        public PartnerDto(String partnerFunction, String partnerNumber) {
            this.partnerFunction = partnerFunction;
            this.partnerNumber = partnerNumber;
        }
    }

    public class PartnerAddressDto extends PartnerDto {
        public AddressDto address = new AddressDto();
        public PartnerAddressDto(String partnerFunction, String partnerNumber) {
            super(partnerFunction, partnerNumber);
        }
    }

    public class AddressDto {
        public String name = '';
        public String name2 = '';
        public String name3 = '';
        public String name4 = '';
        public String title = '';
        public String street = '';
        public String houseNumber = '';
        public String streetSupplement1 = '';
        public String streetSupplement2 = '';
        public String city = '';
        public String district = '';
        public String postalCode = '';
        public String region = '';
        public String country = '';
        public String phone = '';
        public String vatId = '';
    }

    public class ResponseDto {
        public String id;
        public String sapEnvironmnet;
        public String created;
    }

}