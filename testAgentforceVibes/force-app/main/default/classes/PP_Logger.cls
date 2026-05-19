public with sharing class PP_Logger {
    public enum Severity { INFO, WARN, ERROR }

    private static final Integer MAX_MSG = 32000;
    private static final Integer MAX_STACK = 32000;

    public static String newCorrelationId() {
        return String.valueOf(Crypto.getRandomLong()) + '-' + String.valueOf(DateTime.now().getTime());
    }

    // Convenience overload: no exception
    public static void log(Severity severity, String context, String message, Id sessionId, String correlationId) {
        log(severity, context, message, null, sessionId, correlationId);
    }

    public static void log(
        Severity severity,
        String context,
        String message,
        Exception ex,
        Id sessionId,
        String correlationId
    ) {
        try {
            if (!Schema.sObjectType.Log__c.isCreateable()) return;

            Log__c l = new Log__c();
            l.Severity__c = String.valueOf(severity);
            l.Context__c = safeTrim(context, 255);
            l.Message__c = safeTrim(message, MAX_MSG);
            l.CorrelationId__c = safeTrim(correlationId, 255);
            l.User__c = UserInfo.getUserId();

            // Only assign if field is creatable
            if (sessionId != null && Schema.sObjectType.Log__c.fields.Session__c.isCreateable()) {
                l.Session__c = sessionId;
            }
            if (ex != null && Schema.sObjectType.Log__c.fields.Stack__c.isCreateable()) {
                l.Stack__c = safeTrim(ex.getStackTraceString(), MAX_STACK);
            }

            // Strip any fields the user cannot create (belt-and-suspenders)
            List<SObject> toInsert = new List<SObject>{ l };
            Security.stripInaccessible(AccessType.CREATABLE, toInsert);

            insert toInsert;
        } catch (Exception ignore) {
            // Never block the user flow due to logging failures
        }
    }

    private static String safeTrim(String s, Integer maxLen) {
        if (s == null) return null;
        if (maxLen == null || maxLen <= 0) return s;
        return (s.length() > maxLen) ? s.substring(0, maxLen) : s;
    }
}