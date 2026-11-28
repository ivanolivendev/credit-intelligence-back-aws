package com.creditintelligence.core;

import static org.junit.jupiter.api.Assertions.assertEquals;

import org.junit.jupiter.api.Test;

public final class LocalJourneyTest {
    @Test
    void submits_outbox_and_applies_extraction_result_once() {
        ProposalService service = new ProposalService();
        Proposal proposal = service.create("analyst-a", "proposals/p-1/document.pdf");
        service.submit(proposal.id(), "analyst-a");

        assertEquals(ProposalStatus.PENDING, proposal.status());
        assertEquals(1, service.outbox().size());
        service.receiveExtractionResult(proposal.id(), "extract-p-1-r1", true);
        service.receiveExtractionResult(proposal.id(), "extract-p-1-r1", true);
        assertEquals(ProposalStatus.COMPLETED, proposal.status());
    }
}
