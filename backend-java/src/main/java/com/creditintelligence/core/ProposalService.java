package com.creditintelligence.core;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;

/** Domain core; repository and outbox are replaced by transactional Postgres adapters in B04. */
public final class ProposalService {
    private final Map<String, Proposal> proposals = new HashMap<>();
    private final List<OutboxEvent> outbox = new ArrayList<>();
    private final Map<String, Boolean> processedResults = new HashMap<>();

    public Proposal create(String owner, String documentKey) {
        Proposal proposal = new Proposal(UUID.randomUUID().toString(), owner, documentKey);
        proposals.put(proposal.id(), proposal);
        return proposal;
    }

    public void submit(String proposalId, String requester) {
        Proposal proposal = visibleTo(proposalId, requester);
        if (proposal.status() != ProposalStatus.DRAFT) {
            return;
        }
        proposal.pending();
        outbox.add(new OutboxEvent(proposal.id(), "extract-" + proposal.id() + "-r1", "EXTRACTION_REQUESTED", proposal.documentKey()));
    }

    public void receiveExtractionResult(String proposalId, String operationId, boolean successful) {
        if (processedResults.putIfAbsent(operationId, successful) != null) {
            return;
        }
        Proposal proposal = proposals.get(proposalId);
        if (proposal == null) {
            throw new IllegalArgumentException("Unknown proposal");
        }
        if (successful) {
            proposal.completed();
        }
    }

    public List<OutboxEvent> outbox() { return List.copyOf(outbox); }

    private Proposal visibleTo(String proposalId, String requester) {
        Proposal proposal = proposals.get(proposalId);
        if (proposal == null || !proposal.owner().equals(requester)) {
            throw new IllegalArgumentException("Proposal is not visible");
        }
        return proposal;
    }
}
