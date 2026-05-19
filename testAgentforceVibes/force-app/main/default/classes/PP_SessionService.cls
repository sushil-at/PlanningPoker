public with sharing class PP_SessionService {

    // ---------------- DTOs ----------------

    public class ParticipantDTO {
        @AuraEnabled public Id participantId;
        @AuraEnabled public Id userId;
        @AuraEnabled public String userName;
    }

    public class SessionStateDTO {
        @AuraEnabled public Id sessionId;
        @AuraEnabled public String type;
        @AuraEnabled public String status;
        @AuraEnabled public Boolean isRevealed;
        @AuraEnabled public Id facilitatorId;

        @AuraEnabled public Integer participantCount;
        @AuraEnabled public Integer voteCount;
        @AuraEnabled public Integer retroItemCount;

        @AuraEnabled public List<ParticipantDTO> participants;
    }

    // ---------------- Public API (LWC) ----------------

    @AuraEnabled
    public static Id createSession(String typeValue, String targetRecordId) {
        String corr = PP_Logger.newCorrelationId();
        try {
            requireSessionCreateAccess();

            Session__c s = new Session__c();
            s.Type__c = typeValue;
            s.Status__c = 'Active';
            s.Facilitator__c = UserInfo.getUserId();
            s.TargetRecordId__c = targetRecordId;
            s.IsRevealed__c = false;

            List<SObject> toInsert = new List<SObject>{ s };
            Security.stripInaccessible(AccessType.CREATABLE, toInsert);
            insert toInsert;

            // Optional: publish event (best-effort)
            PP_EventService.publish(
                s.Id,
                'SESSION_CREATED',
                JSON.serialize(new Map<String, Object>{ 'sessionId' => s.Id }),
                corr
            );

            return s.Id;

        } catch (AuraHandledException ahe) {
            PP_Logger.log(PP_Logger.Severity.WARN, 'PP_SessionService.createSession', ahe.getMessage(), ahe, null, corr);
            throw ahe;
        } catch (Exception ex) {
            PP_Logger.log(PP_Logger.Severity.ERROR, 'PP_SessionService.createSession', 'Create session failed', ex, null, corr);
            throw PP_Error.aura('Unable to create session.', corr);
        }
    }

    @AuraEnabled
    public static Id joinSession(Id sessionId) {
        String corr = PP_Logger.newCorrelationId();
        try {
            if (sessionId == null) throw PP_Error.aura('Missing sessionId.', corr);

            requireSessionReadable();
            requireParticipantCreateable();

            // Ensures session exists + user can access it
            querySession(sessionId);

            // Idempotent join
            SessionParticipant__c existing = queryParticipant(sessionId, UserInfo.getUserId());
            if (existing != null) return existing.Id;

            SessionParticipant__c p = new SessionParticipant__c(
                Session__c = sessionId,
                User__c = UserInfo.getUserId()
            );

            List<SObject> toInsert = new List<SObject>{ p };
            Security.stripInaccessible(AccessType.CREATABLE, toInsert);

            try {
                insert toInsert;
            } catch (DmlException dmlex) {
                // Graceful handling if there is a race/duplicate (e.g., unique constraint)
                SessionParticipant__c again = queryParticipant(sessionId, UserInfo.getUserId());
                if (again != null) return again.Id;
                throw dmlex;
            }

            PP_EventService.publish(
                sessionId,
                'JOIN',
                JSON.serialize(new Map<String, Object>{ 'participantId' => p.Id }),
                corr
            );

            return p.Id;

        } catch (AuraHandledException ahe) {
            PP_Logger.log(PP_Logger.Severity.WARN, 'PP_SessionService.joinSession', ahe.getMessage(), ahe, sessionId, corr);
            throw ahe;
        } catch (Exception ex) {
            PP_Logger.log(PP_Logger.Severity.ERROR, 'PP_SessionService.joinSession', 'Join session failed', ex, sessionId, corr);
            throw PP_Error.aura('Unable to join session.', corr);
        }
    }

    @AuraEnabled(cacheable=true)
    public static SessionStateDTO getSessionState(Id sessionId) {
        String corr = PP_Logger.newCorrelationId();
        try {
            if (sessionId == null) throw PP_Error.aura('Missing sessionId.', corr);

            requireSessionReadable();
            requireParticipantReadable();

            Session__c s = querySession(sessionId);
            List<SessionParticipant__c> parts = queryParticipants(sessionId);

            Set<Id> userIds = new Set<Id>();
            for (SessionParticipant__c p : parts) {
                if (p.User__c != null) userIds.add(p.User__c);
            }
            Map<Id, String> userNamesById = queryUserNames(userIds);

            Integer voteCount = queryVoteCount(sessionId);
            Integer retroCount = queryRetroItemCount(sessionId);

            SessionStateDTO dto = new SessionStateDTO();
            dto.sessionId = s.Id;
            dto.type = s.Type__c;
            dto.status = s.Status__c;
            dto.isRevealed = s.IsRevealed__c;
            dto.facilitatorId = s.Facilitator__c;

            dto.participantCount = parts.size();
            dto.voteCount = voteCount;
            dto.retroItemCount = retroCount;

            dto.participants = new List<ParticipantDTO>();
            for (SessionParticipant__c p : parts) {
                ParticipantDTO pd = new ParticipantDTO();
                pd.participantId = p.Id;
                pd.userId = p.User__c;
                pd.userName = userNamesById.get(p.User__c); // null if not accessible
                dto.participants.add(pd);
            }

            return dto;

        } catch (AuraHandledException ahe) {
            PP_Logger.log(PP_Logger.Severity.WARN, 'PP_SessionService.getSessionState', ahe.getMessage(), ahe, sessionId, corr);
            throw ahe;
        } catch (Exception ex) {
            PP_Logger.log(PP_Logger.Severity.ERROR, 'PP_SessionService.getSessionState', 'Get state failed', ex, sessionId, corr);
            throw PP_Error.aura('Unable to load session.', corr);
        }
    }

    // ---------------- Access checks ----------------

    private static void requireSessionCreateAccess() {
        if (!Schema.sObjectType.Session__c.isCreateable()) {
            throw new AuraHandledException('Insufficient access to create Session.');
        }
        if (!Schema.sObjectType.Session__c.fields.Type__c.isCreateable()
         || !Schema.sObjectType.Session__c.fields.Status__c.isCreateable()
         || !Schema.sObjectType.Session__c.fields.Facilitator__c.isCreateable()
         || !Schema.sObjectType.Session__c.fields.TargetRecordId__c.isCreateable()
         || !Schema.sObjectType.Session__c.fields.IsRevealed__c.isCreateable()) {
            throw new AuraHandledException('Insufficient field access to create Session.');
        }
    }

    private static void requireSessionReadable() {
        if (!Schema.sObjectType.Session__c.isAccessible()) {
            throw new AuraHandledException('Insufficient access to read Session.');
        }
        if (!Schema.sObjectType.Session__c.fields.Type__c.isAccessible()
         || !Schema.sObjectType.Session__c.fields.Status__c.isAccessible()
         || !Schema.sObjectType.Session__c.fields.Facilitator__c.isAccessible()
         || !Schema.sObjectType.Session__c.fields.IsRevealed__c.isAccessible()) {
            throw new AuraHandledException('Insufficient field access to read Session.');
        }
    }

    private static void requireParticipantCreateable() {
        if (!Schema.sObjectType.SessionParticipant__c.isCreateable()) {
            throw new AuraHandledException('Insufficient access to join session.');
        }
        if (!Schema.sObjectType.SessionParticipant__c.fields.Session__c.isCreateable()
         || !Schema.sObjectType.SessionParticipant__c.fields.User__c.isCreateable()) {
            throw new AuraHandledException('Insufficient field access to join session.');
        }
    }

    private static void requireParticipantReadable() {
        if (!Schema.sObjectType.SessionParticipant__c.isAccessible()) {
            throw new AuraHandledException('Insufficient access to read participants.');
        }
        if (!Schema.sObjectType.SessionParticipant__c.fields.User__c.isAccessible()
         || !Schema.sObjectType.SessionParticipant__c.fields.Session__c.isAccessible()) {
            throw new AuraHandledException('Insufficient field access to read participants.');
        }
    }

    // ---------------- Centralized queries ----------------

    @TestVisible
    private static Session__c querySession(Id sessionId) {
        List<Session__c> rows = [
            SELECT Id, Type__c, Status__c, Facilitator__c, IsRevealed__c, TargetRecordId__c
            FROM Session__c
            WHERE Id = :sessionId
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];
        if (rows.isEmpty()) throw new AuraHandledException('Session not found.');
        return rows[0];
    }

    @TestVisible
    private static SessionParticipant__c queryParticipant(Id sessionId, Id userId) {
        if (sessionId == null || userId == null) return null;
                List<SessionParticipant__c> rows = [
            SELECT Id, Session__c, User__c
            FROM SessionParticipant__c
            WHERE Session__c = :sessionId
              AND User__c = :userId
            WITH SECURITY_ENFORCED
            LIMIT 1
        ];
        return rows.isEmpty() ? null : rows[0];
    }

    @TestVisible
    private static List<SessionParticipant__c> queryParticipants(Id sessionId) {
        return [
            SELECT Id, User__c
            FROM SessionParticipant__c
            WHERE Session__c = :sessionId
            WITH SECURITY_ENFORCED
            ORDER BY CreatedDate ASC
        ];
    }

    @TestVisible
    private static Map<Id, String> queryUserNames(Set<Id> userIds) {
        Map<Id, String> out = new Map<Id, String>();
        if (userIds == null || userIds.isEmpty()) return out;

        if (!Schema.sObjectType.User.isAccessible()
         || !Schema.sObjectType.User.fields.Name.isAccessible()) {
            return out;
        }

        for (User u : [
            SELECT Id, Name
            FROM User
            WHERE Id IN :userIds
            WITH SECURITY_ENFORCED
        ]) {
            out.put(u.Id, u.Name);
        }
        return out;
    }

    @TestVisible
    private static Integer queryVoteCount(Id sessionId) {
        // Aggregate queries can't use WITH SECURITY_ENFORCED; do manual access gating.
        if (!Schema.sObjectType.Vote__c.isAccessible()) return 0;
        if (!Schema.sObjectType.Vote__c.fields.Session__c.isAccessible()) return 0;

        AggregateResult[] ar = [
            SELECT COUNT(Id) c
            FROM Vote__c
            WHERE Session__c = :sessionId
        ];
        return ar.isEmpty() ? 0 : (Integer) ar[0].get('c');
    }

    @TestVisible
    private static Integer queryRetroItemCount(Id sessionId) {
        // If RetroItem__c does not exist in your org yet, REMOVE this method + its call above.
        if (!Schema.sObjectType.RetroItem__c.isAccessible()) return 0;
        if (!Schema.sObjectType.RetroItem__c.fields.Session__c.isAccessible()) return 0;

        AggregateResult[] ar = [
            SELECT COUNT(Id) c
            FROM RetroItem__c
            WHERE Session__c = :sessionId
        ];
        return ar.isEmpty() ? 0 : (Integer) ar[0].get('c');
    }
    
    @AuraEnabled
    public static void revealSession(Id sessionId) {
        String corr = PP_Logger.newCorrelationId();
        try {
            if (sessionId == null) throw PP_Error.aura('Missing sessionId.', corr);
    
            requireSessionReadable();
            requireSessionUpdateable();
    
            Session__c s = querySession(sessionId);
            // Optional: only facilitator can reveal
            if (s.Facilitator__c != UserInfo.getUserId()) {
                throw PP_Error.aura('Only the facilitator can reveal votes.', corr);
            }
    
            s.IsRevealed__c = true;
    
            List<SObject> toUpdate = new List<SObject>{ s };
            Security.stripInaccessible(AccessType.UPDATABLE, toUpdate);
            update toUpdate;
    
            PP_EventService.publish(
                sessionId,
                'REVEALED',
                JSON.serialize(new Map<String,Object>{ 'sessionId' => sessionId }),
                corr
            );
    
        } catch (AuraHandledException ahe) {
            PP_Logger.log(PP_Logger.Severity.WARN, 'PP_SessionService.revealSession', ahe.getMessage(), ahe, sessionId, corr);
            throw ahe;
        } catch (Exception ex) {
            PP_Logger.log(PP_Logger.Severity.ERROR, 'PP_SessionService.revealSession', 'Reveal failed', ex, sessionId, corr);
            throw PP_Error.aura('Unable to reveal session.', corr);
        }
    }
    
    private static void requireSessionUpdateable() {
        if (!Schema.sObjectType.Session__c.isUpdateable()) {
            throw new AuraHandledException('Insufficient access to update Session.');
        }
        if (!Schema.sObjectType.Session__c.fields.IsRevealed__c.isUpdateable()) {
            throw new AuraHandledException('Insufficient field access to reveal session.');
        }
    }
}