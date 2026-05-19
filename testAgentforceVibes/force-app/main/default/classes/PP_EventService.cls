public with sharing class PP_EventService {
    public static void publish(Id sessionId, String typeValue, String payloadJson) {
        publish(sessionId, typeValue, payloadJson, null);
    }

    public static void publish(Id sessionId, String typeValue, String payloadJson, String correlationId) {
        try {
            if (sessionId == null) return;
            if (String.isBlank(typeValue)) return;
            if (payloadJson == null) payloadJson = '{}';

            SessionEvent__e evt = new SessionEvent__e(
                SessionId__c = String.valueOf(sessionId),
                Type__c = typeValue,
                Payload__c = payloadJson,
                ActorUserId__c = UserInfo.getUserId(),
                SchemaVersion__c = '1' 
            );

            // Only if your Platform Event has this field:
            // evt.CorrelationId__c = correlationId;

            EventBus.publish(evt);

        } catch (Exception ex) {
            PP_Logger.log(
                PP_Logger.Severity.ERROR,
                'PP_EventService.publish',
                'Failed to publish event type=' + typeValue,
                ex,
                sessionId,
                correlationId
            );
        }
    }
}