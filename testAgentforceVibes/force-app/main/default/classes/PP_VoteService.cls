public with sharing class PP_VoteService {

    @AuraEnabled
    public static Id castVote(Id sessionId, String voteValue) {
        try {
            if (sessionId == null) throw new AuraHandledException('Missing sessionId.');
            if (String.isBlank(voteValue)) throw new AuraHandledException('Missing vote.');

            requireVoteWriteAccess();

            // Ensure session exists + is readable
            Session__c s = [
                SELECT Id, Facilitator__c, IsRevealed__c
                FROM Session__c
                WHERE Id = :sessionId
                WITH SECURITY_ENFORCED
                LIMIT 1
            ];

            // Require the current user to be a participant
            SessionParticipant__c p = [
                SELECT Id, Session__c, User__c
                FROM SessionParticipant__c
                WHERE Session__c = :sessionId
                  AND User__c = :UserInfo.getUserId()
                WITH SECURITY_ENFORCED
                LIMIT 1
            ];

            // One vote per participant per session (update if exists)
            List<Vote__c> existing = [
                SELECT Id, VoteValue__c
                FROM Vote__c
                WHERE Session__c = :sessionId
                  AND Participant__c = :p.Id
                WITH SECURITY_ENFORCED
                LIMIT 1
            ];

            Vote__c v;
            if (existing.isEmpty()) {
                v = new Vote__c(
                    Session__c = sessionId,
                    Participant__c = p.Id,
                    VoteValue__c = voteValue
                );

                List<SObject> toInsert = new List<SObject>{ v };
                Security.stripInaccessible(AccessType.CREATABLE, toInsert);
                insert toInsert;

                v = (Vote__c)toInsert[0];
            } else {
                v = existing[0];
                v.VoteValue__c = voteValue;

                List<SObject> toUpdate = new List<SObject>{ v };
                Security.stripInaccessible(AccessType.UPDATABLE, toUpdate);
                update toUpdate;

                v = (Vote__c)toUpdate[0];
            }

            PP_EventService.publish(
                sessionId,
                'VOTE',
                JSON.serialize(new Map<String, Object>{ 'participantId' => p.Id })
            );

            return v.Id;

        } catch (QueryException qe) {
            // Most common cause: user isn't a participant or can't read required records/fields
            PP_Logger.log(PP_Logger.Severity.WARN, 'PP_VoteService.castVote', 'Vote failed (query).', qe, sessionId, null);
            throw new AuraHandledException('You must join the session before voting.');
        } catch (Exception ex) {
            PP_Logger.log(PP_Logger.Severity.ERROR, 'PP_VoteService.castVote', 'Vote failed.', ex, sessionId, null);
            throw new AuraHandledException('Unable to cast vote.');
        }
    }

    @AuraEnabled
    public static void reveal(Id sessionId) {
        try {
            if (sessionId == null) throw new AuraHandledException('Missing sessionId.');

            requireSessionUpdateAccess();

            Session__c s = [
                SELECT Id, Facilitator__c, IsRevealed__c
                FROM Session__c
                WHERE Id = :sessionId
                WITH SECURITY_ENFORCED
                LIMIT 1
            ];

            if (s.Facilitator__c != UserInfo.getUserId()) {
                throw new AuraHandledException('Only the facilitator can reveal votes.');
            }

            s.IsRevealed__c = true;

            List<SObject> toUpdate = new List<SObject>{ s };
            Security.stripInaccessible(AccessType.UPDATABLE, toUpdate);
            update toUpdate;

            PP_EventService.publish(
                sessionId,
                'REVEAL',
                JSON.serialize(new Map<String, Object>{ 'revealed' => true })
            );

        } catch (Exception ex) {
            PP_Logger.log(PP_Logger.Severity.ERROR, 'PP_VoteService.reveal', 'Reveal failed.', ex, sessionId, null);
            throw new AuraHandledException('Unable to reveal.');
        }
    }

    @AuraEnabled
    public static void reset(Id sessionId) {
        try {
            if (sessionId == null) throw new AuraHandledException('Missing sessionId.');

            requireVoteDeleteAccess();
            requireSessionUpdateAccess();

            Session__c s = [
                SELECT Id, Facilitator__c, IsRevealed__c
                FROM Session__c
                WHERE Id = :sessionId
                WITH SECURITY_ENFORCED
                LIMIT 1
            ];

            if (s.Facilitator__c != UserInfo.getUserId()) {
                throw new AuraHandledException('Only the facilitator can reset.');
            }

            List<Vote__c> votes = [
                SELECT Id
                FROM Vote__c
                WHERE Session__c = :sessionId
                WITH SECURITY_ENFORCED
            ];
            if (!votes.isEmpty()) delete votes;

            s.IsRevealed__c = false;

            List<SObject> toUpdate = new List<SObject>{ s };
            Security.stripInaccessible(AccessType.UPDATABLE, toUpdate);
            update toUpdate;

            PP_EventService.publish(
                sessionId,
                'RESET',
                JSON.serialize(new Map<String, Object>{ 'reset' => true })
            );

        } catch (Exception ex) {
            PP_Logger.log(PP_Logger.Severity.ERROR, 'PP_VoteService.reset', 'Reset failed.', ex, sessionId, null);
            throw new AuraHandledException('Unable to reset.');
        }
    }

    // ---------------- Access checks ----------------

    private static void requireVoteWriteAccess() {
        if (!Schema.sObjectType.Vote__c.isCreateable() && !Schema.sObjectType.Vote__c.isUpdateable()) {
            throw new AuraHandledException('Insufficient access to vote.');
        }

        if (!Schema.sObjectType.Vote__c.fields.Session__c.isCreateable()
         || !Schema.sObjectType.Vote__c.fields.Participant__c.isCreateable()
         || !Schema.sObjectType.Vote__c.fields.VoteValue__c.isCreateable()) {
            throw new AuraHandledException('Insufficient field access to vote.');
        }

        if (!Schema.sObjectType.Vote__c.fields.VoteValue__c.isUpdateable()) {
            throw new AuraHandledException('Insufficient field access to update vote.');
        }
    }

    private static void requireVoteDeleteAccess() {
        if (!Schema.sObjectType.Vote__c.isDeletable()) {
            throw new AuraHandledException('Insufficient access to reset votes.');
        }
    }

    private static void requireSessionUpdateAccess() {
        if (!Schema.sObjectType.Session__c.isUpdateable()) {
            throw new AuraHandledException('Insufficient access to update Session.');
        }
        if (!Schema.sObjectType.Session__c.fields.IsRevealed__c.isUpdateable()) {
            throw new AuraHandledException('Insufficient field access to update Session.');
        }
    }
}