package com.creditintelligence.core;

import java.util.UUID;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
class PersistentProposalService {
    private final ProposalRepository proposals; private final OutboxRepository outbox; private final ExplanationPort explanations;
    PersistentProposalService(ProposalRepository proposals, OutboxRepository outbox, ExplanationPort explanations) { this.proposals = proposals; this.outbox = outbox; this.explanations = explanations; }
    @Transactional ProposalEntity create(String owner, String documentKey) { return proposals.save(new ProposalEntity(owner, documentKey)); }
    @Transactional void submit(UUID id, String owner) {
        ProposalEntity proposal = proposals.findById(id).filter(p -> p.ownerId.equals(owner)).orElseThrow(() -> new IllegalArgumentException("Proposal is not visible"));
        if (!"DRAFT".equals(proposal.status)) return;
        proposal.status = "PENDING";
        String operationId = "extract-" + proposal.id + "-r1";
        outbox.save(new OutboxEventEntity(proposal.id, operationId, "{\"s3ObjectKey\":\"" + proposal.documentKey + "\",\"documentRevision\":1}"));
    }
    @Transactional FinancialAnalysis analyze(UUID id, String owner, FinancialInputs inputs) {
        ProposalEntity proposal = proposals.findById(id).filter(p -> p.ownerId.equals(owner)).orElseThrow(() -> new IllegalArgumentException("Proposal is not visible"));
        if (!"COMPLETED".equals(proposal.status)) throw new IllegalStateException("Dossier requires completed extraction");
        FinancialAnalysis analysis = FinancialAnalysis.calculate(inputs);
        proposal.dossier = "{\"disposableIncome\":\"" + analysis.disposableIncome() + "\",\"capacity\":\"" + analysis.capacity() + "\",\"debtToIncomeRatio\":\"" + analysis.debtToIncomeRatio() + "\",\"explanation\":\"" + explanations.explain(analysis) + "\"}";
        return analysis;
    }
    @Transactional void decide(UUID id, String owner, String decision) {
        ProposalEntity proposal = proposals.findById(id).filter(p -> p.ownerId.equals(owner)).orElseThrow(() -> new IllegalArgumentException("Proposal is not visible"));
        if (!"COMPLETED".equals(proposal.status) || proposal.dossier == null) throw new IllegalStateException("Dossier is incomplete");
        if (!"APPROVED".equals(decision) && !"REJECTED".equals(decision)) throw new IllegalArgumentException("Invalid decision");
        proposal.decision = decision; proposal.decisionBy = owner;
    }
    @Transactional void archive(UUID id, String admin, String reason) {
        if (reason == null || reason.isBlank()) throw new IllegalArgumentException("Archive reason is required");
        ProposalEntity proposal = proposals.findById(id).orElseThrow(() -> new IllegalArgumentException("Proposal does not exist"));
        proposal.archivedAt = java.time.Instant.now();
        proposal.archivedBy = admin;
        proposal.archiveReason = reason;
    }
}
