import { LightningElement, wire, track } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import { refreshApex } from '@salesforce/apex';

import getSessionState from '@salesforce/apex/PP_SessionService.getSessionState';
import createSession from '@salesforce/apex/PP_SessionService.createSession';
import joinSession from '@salesforce/apex/PP_SessionService.joinSession';

import castVote from '@salesforce/apex/PP_VoteService.castVote';
import reveal from '@salesforce/apex/PP_VoteService.reveal';
import reset from '@salesforce/apex/PP_VoteService.reset';
import USER_ID from '@salesforce/user/Id';


// Optional real-time (remove if you are not using empApi)
import { subscribe, unsubscribe, onError } from 'lightning/empApi';

export default class PpSessionApp extends LightningElement {
    // UI state
    sessionId;
    sessionIdInput = '';
    state;
    errorMessage;
    isLoading = false;

    // wire ref for refreshApex
    wiredStateResult;

    // vote values max 8
    voteOptions = ['0', '0.5', '1', '2', '3', '5', '8'];

    // empApi (optional)
    channelName = '/event/SessionEvent__e';
    subscription = null;

    // ---------- Wire ----------
    @wire(getSessionState, { sessionId: '$sessionId' })
    wiredState(result) {
        this.wiredStateResult = result;
        const { data, error } = result;

        if (data) {
            this.state = this.normalizeState(data);
            this.errorMessage = undefined;
        } else if (error) {
            this.state = undefined;
            this.errorMessage = this.normalizeError(error);
        }
    }

    // ---------- Lifecycle ----------
    connectedCallback() {
        // comment these 3 lines if you don't use Platform Events
        this.registerErrorListener();
        this.subscribeToEvents();
    }

    disconnectedCallback() {
        // comment this line if you don't use Platform Events
        this.unsubscribeFromEvents();
    }

    // ---------- Computed (used by HTML) ----------
    get hasState() {
        return !!this.state?.sessionId;
    }

    get participantCount() {
        return this.state?.participants?.length || 0;
    }

    get votedCount() {
        return (this.state?.participants || []).filter((p) => !!p.voteValue).length;
    }

    get isJoined() {
        return (this.state?.participants || []).some((p) => p.userId === USER_ID);
    }

    get isVoteDisabled() {
        return !this.hasState || !this.isJoined || this.isLoading;
    }

    get joinHint() {
        if (!this.hasState) return '';
        return this.isJoined ? 'You have joined.' : 'Join is required before you can vote.';
    }

    get selectedVote() {
        const me = (this.state?.participants || []).find((p) => p.userId === USER_ID);
        return me?.voteValue || null;
    }
    get statusLabel() {
        return this.state?.status ? `Status: ${this.state.status}` : 'Status: —';
    }

    get revealedLabel() {
        const r = this.state?.isRevealed;
        if (r === true) return 'Revealed: Revealed';
        if (r === false) return 'Revealed: Hidden';
        return 'Revealed: —';
    }

    get typeLabel() {
        return this.state?.type ? `Type: ${this.state.type}` : 'Type: —';
    }
    get hasSession() {
    // choose the property that is truly present when session is loaded
        return !!this.state?.sessionId;
    }

    get voteButtons() {
        const selected = this.selectedVote;
        return this.voteOptions.map((v) => {
            const isSelected = selected === v;
            return {
                value: v,
                className: `vote-card${isSelected ? ' is-selected' : ''}`,
                ariaPressed: isSelected ? 'true' : 'false',
                title: isSelected ? `Selected: ${v}` : `Vote ${v}`
            };
        });
    }

    // ---------- Handlers ----------
    handleSessionIdInputChange(event) {
        this.sessionIdInput = (event.target.value || '').trim();
    }

    handleLoad() {
        this.errorMessage = undefined;
        this.sessionId = this.sessionIdInput || undefined;
    }

    async handleCreateSession() {
        this.errorMessage = undefined;
        this.isLoading = true;
        try {
            const newSessionId = await createSession();
            this.sessionId = newSessionId;
            this.sessionIdInput = newSessionId;
            await refreshApex(this.wiredStateResult);
        } catch (e) {
            this.errorMessage = this.normalizeError(e);
        } finally {
            this.isLoading = false;
        }
    }

    async handleJoin() {
        try {
            this.isLoading = true;

            await joinSession({
                sessionId: this.sessionIdInput || this.state?.sessionId,
                userId: USER_ID
            });

            await this.refreshState();
        } catch (e) {
            this.errorMessage = this.reduceError(e);
        } finally {
            this.isLoading = false;
        }
    }

    async handleVote(event) {
        if (this.isVoteDisabled) return;

        const value = event.currentTarget?.dataset?.value;
        if (!value) return;

        this.errorMessage = undefined;
        this.isLoading = true;
        try {
            await castVote({ sessionId: this.sessionId, voteValue: value });
            await refreshApex(this.wiredStateResult);
        } catch (e) {
            this.errorMessage = this.normalizeError(e);
        } finally {
            this.isLoading = false;
        }
    }

    async handleReveal() {
        console.log('handleReveal sessionId=', this.sessionId);
        if (!this.sessionId) return;

        this.errorMessage = undefined;
        this.isLoading = true;
        try {
            await reveal({ sessionId: this.sessionId });
            await refreshApex(this.wiredStateResult);
        } catch (e) {
            this.errorMessage = this.normalizeError(e);
        } finally {
            this.isLoading = false;
        }
    }

    async handleReset() {
        if (!this.sessionId) return;

        this.errorMessage = undefined;
        this.isLoading = true;
        try {
            await reset({ sessionId: this.sessionId });
            await refreshApex(this.wiredStateResult);
        } catch (e) {
            this.errorMessage = this.normalizeError(e);
        } finally {
            this.isLoading = false;
        }
    }

    // ---------- Platform Events (optional) ----------
    async subscribeToEvents() {
        try {
            if (this.subscription) return;

            this.subscription = await subscribe(this.channelName, -1, async () => {
                // Refresh on any event. (Optional: add sessionId filtering if your PE payload includes it)
                await refreshApex(this.wiredStateResult);
            });
        } catch (e) {
            // Do not break page if subscription fails
            // eslint-disable-next-line no-console
            console.warn('empApi subscribe failed', e);
        }
    }

    async unsubscribeFromEvents() {
        try {
            if (!this.subscription) return;
            await unsubscribe(this.subscription, () => {});
            this.subscription = null;
        } catch (e) {
            // eslint-disable-next-line no-console
            console.warn('empApi unsubscribe failed', e);
        }
    }

    registerErrorListener() {
        try {
            onError((error) => {
                // eslint-disable-next-line no-console
                console.warn('empApi error', error);
            });
        } catch (e) {
            // ignore
        }
    }

    // ---------- Helpers ----------
    normalizeState(raw) {
        const rawParticipants = raw.participants || raw.Participants || [];
        const participants = rawParticipants.map((p, idx) => ({
            key: p.id || p.Id || `${idx}`,
            userId: p.userId || p.UserId || p.UserId__c || p.User__c,
            displayName:
                p.displayName || p.Name || p.UserName || p.User__r?.Name || `Participant ${idx + 1}`,
            voteValue: (p.voteValue || p.VoteValue || p.VoteValue__c || p.Vote__c || '').toString()
        }));

        return {
            sessionId: raw.sessionId || raw.Id || raw.id,
            type: raw.type || raw.Type || raw.Type__c,
            status: raw.status || raw.Status || raw.Status__c,
            revealed: raw.revealed ?? raw.Revealed ?? raw.Revealed__c,
            participants
        };
    }

    normalizeError(e) {
        // Handles Apex errors and JS errors
        if (Array.isArray(e?.body)) {
            return e.body.map((x) => x.message).join(', ');
        }
        return e?.body?.message || e?.message || 'Unknown error';
    }
}