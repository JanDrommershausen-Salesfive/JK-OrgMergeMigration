/**
 * @description       :
 * @author            : Simonas Balčius
 * @group             :
 * @last modified on  : 10-14-2024
 * @last modified by  : Simonas Balčius
**/
public abstract inherited sharing class SapApi {

    @TestVisible
    protected HttpLogger logger;

    protected HttpRequest request {
        get;
        set { this.logger.log(this.request = value); }
    }
    protected HttpResponse response {
        get;
        set { this.logger.log(this.response = value); }
    }

    private String baseUrl = SapConfig.getInstance().getServicesEndpoint();
    private Object body;

    public SapApi() {
        this.logger = this.useLogger();
    }

    /**
     * Implemented in child classes.
     * Used for error logging - tag the error log with the name of the class.
     * @return  `String`
     */
    protected abstract String getClassName();

    /**
     * Allow child classes to override the logger implementation
     * @return `HttpLogger`
     */
    protected virtual HttpLogger useLogger() {
        return new SapApi.SapLogger().withTag(this.getClassName());
    }

    /**
     * Method used to build and send the configured Http request without body
     * @return `Object` - Parsed Http respnse
     */
    protected Object sendHttpRequest() {
        return this.sendHttpRequest(null);
    }

    /**
     * Method used to build and send the configured Http request with body
     * @return `Object` - Parsed Http respnse
     */
    protected Object sendHttpRequest(Object body) {
        if (body != null) {
            this.body = body;
        }
        this.request = this.createHttpRequest();
        this.response = new Http().send(request);
        if (this.response.getStatusCode() == 401) {
            this.logger.info('Received 401 response for endpoint ' + this.request.getEndpoint() + '. Refreshing access token and retrying the request.');
            this.response = new Http().send(request);
        }
        this.validateResponse();
        return this.parseResponse();
    }

    /**
     * Method for creating the Http Request based on the child class implementation and parameters
     * @return `HttpRequest`
     */
    protected virtual HttpRequest createHttpRequest() {
        HttpRequest request = new HttpRequest();
        request.setEndpoint(this.getEndpoint());
        request.setMethod(this.getHttpMethod());
        Integer timeoutInMilliseconds = this.getTimeoutInMilliseconds();
        if (timeoutInMilliseconds != null) {
            if (timeoutInMilliseconds < 1 || timeoutInMilliseconds > 120 * 1000) {
                throw new ApiSettingsException('Accepted Timout value is between 1 and 120,000 milliseconds. Configured: ' + timeoutInMilliseconds + 'ms.');
            }
            request.setTimeout(timeoutInMilliseconds);
        }
        Map<String, String> headers = this.getHeaders();
        for (String key : headers.keySet()) {
            request.setHeader(key, headers.get(key));
        }
        String requestBody = this.getRequestBody();
        if (String.isNotBlank(this.getRequestBody())) {
            request.setBody(
                this.formatRequestJson(requestBody)
            );
        }
        return request;
    }

    /**
     * Child classes can call `super.getEndpoint()` to get the base endpoint.
     * @return `String` - base URL Sap Services endpoint.
     */
    protected virtual String getEndpoint() {
        return this.baseUrl;
    }

    /**
     * To be implemented in child classes
     * in order to define the Http method to be used for the request.
     * @return `String` - Http method to be used for a callout
     */
    protected abstract String getHttpMethod();

    /**
     * Returns a timeout for the request between 1 and 120,000 milliseconds.
     * The timeout is the maximum time to wait for establishing the HTTP connection.
     * The same timeout is used for waiting for the request to start.
     * When the request is executing, such as retrieving or posting data, the connection is kept alive until the request finishes.
     * @return `Integer` timeoutInMilliseconds
     */
    protected virtual Integer getTimeoutInMilliseconds() {
        return null;
    }

    /**
     * To be implemented in child classes
     * in order to define the values to be included into request header.
     * @return `Map<String, String>` - values to be added
     */
    protected virtual Map<String, String> getHeaders() {
        return new Map<String, String> {
            'Content-Type' => 'application/json'
        };
    }

    /**
     * Method for converting the body to a string value to be sent in Http request
     * @return `String` - string representation of the request body
     */
    protected abstract String getRequestBody();

    /**
     * Method that allows replacing the request body before sending.
     * E.g., when DTO properties contain restircted field names.
     * @param requestJson - reuquest body already converted to String
     * @return  `String` - modified request body to be sent in Http request
     */
    protected virtual String formatRequestJson(String requestJson) {
        return requestJson;
    }

    /**
     * Method for converting response body to a DTO object.
     * @return `Object` deserialized response body
     */
    protected virtual Object parseResponse() {
        return JSON.deserialize(
            this.formatResponseJson(this.response.getBody()), this.getResponseType()
        );
    }

    /**
     * Method that allows replacing the response body before converting to DTO.
     * E.g., when response properties contain restircted properties.
     * @param requestJson - reuquest body already converted to String
     * @return  `String` - modified request body to be sent in Http request
     */
    protected virtual String formatResponseJson(String responseJson) {
        return responseJson;
    }

    /**
     * Impelemted by child classes - defines the type of the response DTO object.
     * By default, Response body gets deserialized into this type.
     * @return `Type` type the response should be deserialized to
     */
    protected virtual Type getResponseType() {
        throw new IllegalArgumentException('Method must be implemented in child class!');
    }

    /**
     * Check if response code is in 200 range.
     * If not - throw an exception
     */
    protected virtual void validateResponse() {
        if (this.response.getStatusCode() < 200 || this.response.getStatusCode() >= 299) {
            String exceptionMessage;
            try {
                SapError error = (SapError) JSON.deserialize(response.getBody(), SapError.class);
                exceptionMessage = error.getErrorMessage();
            } catch (JSONException e) {
                exceptionMessage = this.response.getStatus() + '\n' + this.response.getBody();
            } finally {
                throw new SapException(exceptionMessage);
            }
        }
    }


    /**
     * Http GET Method wrapper implementation
     */
    public abstract inherited sharing class Get extends SapApi {
        protected override String getHttpMethod() {
            return 'GET';
        }
        protected override virtual String getRequestBody() {
            return null;
        }
    }

    /**
     * Http POST Method wrapper implementation
     */
    public abstract inherited sharing class Post extends SapApi {
        private Boolean doRemoveNullValues = false;
        protected override String getHttpMethod() {
            return 'POST';
        }
        protected override virtual String getRequestBody() {
            return JSON.serialize(this.body, this.doRemoveNullValues);
        }
        protected void setRequestRemoveNullValues(Boolean doRemoveNullValues) {
            this.doRemoveNullValues = doRemoveNullValues;
        }
    }

    /**
     * Http PATCH Method wrapper implementation
     */
    public abstract inherited sharing class Patch extends SapApi {
        private Boolean doRemoveNullValues = false;
        protected override String getHttpMethod() {
            return 'PATCH';
        }
        protected override virtual String getRequestBody() {
            return JSON.serialize(this.body, this.doRemoveNullValues);
        }
        protected void setRequestRemoveNullValues(Boolean doRemoveNullValues) {
            this.doRemoveNullValues = doRemoveNullValues;
        }
    }

    /**
     * Classes for debugging and/or logging HTTP Request and response
     */

    public interface HttpLogger {
        void info(String message);
        void log(HttpRequest request);
        void log(HttpResponse request);
        void log(Exception request, String tag);
        void disabledDebugLogs();
    }

    public virtual class DebugLogger implements HttpLogger {
        private Boolean isDebugEnabled = true;
        public virtual void info(String message) {
            if (this.isDebugEnabled) {
                System.debug(LoggingLevel.INFO, message);
            }
        }
        public virtual void log(HttpRequest request) {
            if (this.isDebugEnabled) {
                System.debug('> Request');
                System.debug('>> Endpoint: ' + request.getEndpoint());
                System.debug('>> Body: ' + request.getBody());
            }
        }
        public virtual void log(HttpResponse response) {
            if (this.isDebugEnabled) {
                System.debug('> Response');
                System.debug('>> Status: ' + response.getStatusCode().toString() + ' - ' + response.getStatus());
                System.debug('>> Body ' + response.getBody());
            }
        }
        public virtual void log(Exception e, String tag) {
            if (this.isDebugEnabled) {
                System.debug('> Exception - ' + tag);
                System.debug(e.getMessage());
                System.debug(e.getStackTraceString());
            }
        }
        public void disabledDebugLogs() {
            this.isDebugEnabled = false;
        }
    }

    public virtual class SapLogger extends DebugLogger {
        private Long requestStartTime;
        private HttpRequest request;
        private String tag;
        public SapLogger withTag(String tag) {
            this.tag = tag;
            return this;
        }
        public virtual override void info(String message) {
            Logger.info(message).addTag(this.tag);
        }
        public virtual override void log(HttpRequest request) {
            this.requestStartTime = System.currentTimeMillis();
            this.request = request;
        }
        public virtual override void log(HttpResponse response) {
            Logger.debug(this.tag + ' HTTP Callout (' + (System.currentTimeMillis() - this.requestStartTime) + 'ms)')
                .setHttpRequestDetails(this.request)
                .setHttpResponseDetails(response)
                .addTag(this.tag);
        }
        public virtual override void log(Exception e, String tag) {
            Logger.error(new LogMessage(
                'Exception occurred: {0}\n{1}',
                e.getMessage(),
                e.getStackTraceString()
            )).addTag(this.tag).addTag(tag);
        }
    }

    /**
     * DTO class used for erorrs
     */

     public class SapError {
        public List<ErrorDetail> errordetail {
            get {
                return this.errordetail ?? new List<ErrorDetail>();
            }
            set;
        }

        public SapError() {}

        public SapError(List<ErrorDetail> errordetail) {
            this();
            this.errordetail = errordetail;
        }

        public Boolean hasErrors() {
            for (ErrorDetail details : this.errordetail) {
                if (details.isError()) {
                    return true;
                }
            }
            return false;
        }

        public List<String> getErrors() {
            List<String> erorrs = new List<String>();
            for (ErrorDetail details : this.errordetail) {
                if (details.isError()) {
                    erorrs.add(details.getMessage());
                }
            }
            return erorrs;
        }

        public String getErrorMessage() {
            return String.join(this.getErrors(), ';\t');
        }
    }

    public class ErrorDetail {
        public String code;
        public String message;
        public String propertyref;
        public String severity;
        public String target;

        public ErrorDetail() {}

        public ErrorDetail(String severity, String message) {
            this();
            this.severity = severity;
            this.message = message;
        }

        public Boolean isError() {
            return this.severity?.equalsIgnoreCase('error') || false;
        }

        public String getMessage() {
            return this.message ?? '-';
        }
    }

    public static String formatDate(Date value) {
        return formatDate((Datetime)value);
    }

    public static String formatDate(Datetime value) {
        return value?.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss\'Z\'') ?? '';
    }

    public virtual class ApiSettingsException extends Exception {}
    public virtual class SapException extends Exception {}
}