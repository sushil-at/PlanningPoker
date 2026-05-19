public with sharing class PP_Error {
    public static AuraHandledException aura(String userMessage, String correlationId) {
        return new AuraHandledException(userMessage + ' (Ref: ' + correlationId + ')');
    }
}