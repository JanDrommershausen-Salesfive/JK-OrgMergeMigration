public with sharing class MultiSelectUtils {

    public static final String SEPARATOR = ';';

    public class CompareRequest {
        @InvocableVariable
        public String left;

        @InvocableVariable
        public String right;

        private Set<String> leftAsList;
        private Set<String> rightAsList;

        public Set<String> leftValues {
            get {
                if (this.leftAsList == null) {
                    this.leftAsList = new Set<String>(this.left?.split(SEPARATOR) ?? new List<String>());
                }
                return this.leftAsList;
            }
        }

        public Set<String> rightValues {
            get {
                if (this.rightAsList == null) {
                    this.rightAsList = new Set<String>(this.right?.split(SEPARATOR) ?? new List<String>());
                }
                return this.rightAsList;
            }
        }

        public CompareRequest() {}

        public CompareRequest(String left, String right) {
            this();
            this.left = left;
            this.right = right;
        }
    }

    public class CompareResult {
        @InvocableVariable(
            label='Matches All'
            description='All values on the right exist on the left'
        )
        public Boolean matchesAll = false;

        @InvocableVariable(
            label='Matches Any'
            description='At least one value on the right exists on the left'
        )
        public Boolean matchesAny = false;

        @InvocableVariable(
            label='Matching Values'
            description='Values that exist on both sides'
        )
        public List<String> matchingValues = new List<String>();

        @InvocableVariable(
            label='Missing Values'
            description='Values that exist on the left but not on the right'
        )
        public List<String> missingValues = new List<String>();

        public CompareResult calculate(CompareRequest request) {
            this.matchesAll = !request.rightValues.isEmpty() && request.leftValues.containsAll(request.rightValues);
            this.matchingValues = this.getCommon(request);
            this.missingValues = this.getMissing(request);
            this.matchesAny = !this.matchingValues.isEmpty();
            return this;
        }

        private List<String> getCommon(CompareRequest request) {
            Set<String> leftCopy = new Set<String>(request.leftValues);
            leftCopy.retainAll(request.rightValues);
            return new List<String>(leftCopy);
        }

        private List<String> getMissing(CompareRequest request) {
            Set<String> leftCopy = new Set<String>(request.leftValues);
            leftCopy.removeAll(request.rightValues);
            return new List<String>(leftCopy);
        }
    }


    @InvocableMethod(
        label='Compare Multi-Picklist Values'
        description='Compares two multi-picklist values and returns a result'
    )
    public static List<CompareResult> comparePicklsitValues(List<CompareRequest> compareRequest) {
        List<CompareResult> results = new List<CompareResult>();
        for (CompareRequest req : compareRequest) {
            results.add(new CompareResult().calculate(req));
        }
        return results;
    }
}