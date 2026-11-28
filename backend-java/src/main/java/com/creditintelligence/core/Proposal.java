package com.creditintelligence.core;

public final class Proposal {
    private final String id;
    private final String owner;
    private final String documentKey;
    private ProposalStatus status = ProposalStatus.DRAFT;

    Proposal(String id, String owner, String documentKey) {
        this.id = id;
        this.owner = owner;
        this.documentKey = documentKey;
    }

    public String id() { return id; }
    public String owner() { return owner; }
    public String documentKey() { return documentKey; }
    public ProposalStatus status() { return status; }
    void pending() { status = ProposalStatus.PENDING; }
    void completed() { status = ProposalStatus.COMPLETED; }
}
