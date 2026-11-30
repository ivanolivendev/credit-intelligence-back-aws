package com.creditintelligence.core;

import java.util.UUID;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
class PersistentProposalService {
    private final ProposalRepository proposals; private final OutboxRepository outbox; private final ObjectMapper json;
    PersistentProposalService(ProposalRepository proposals, OutboxRepository outbox, ObjectMapper json) { this.proposals = proposals; this.outbox = outbox; this.json = json; }
    @Transactional ProposalEntity create(String owner, String documentKey) { return proposals.save(new ProposalEntity(owner, documentKey)); }
    @Transactional ProposalEntity create(String owner, UUID id, String documentKey) { return proposals.save(new ProposalEntity(id, owner, documentKey)); }
    @Transactional(readOnly = true) Page<ProposalEntity> list(String owner, boolean admin, Pageable pageable) {
        return admin ? proposals.findByArchivedAtIsNullOrderByCreatedAtDesc(pageable)
                : proposals.findByOwnerIdAndArchivedAtIsNullOrderByCreatedAtDesc(owner, pageable);
    }
    @Transactional(readOnly = true) ProposalEntity get(UUID id, String owner, boolean admin) {
        return proposals.findById(id).filter(proposal -> admin || proposal.ownerId.equals(owner))
                .orElseThrow(ProposalNotVisibleException::new);
    }
    @Transactional ProposalEntity submit(UUID id, String owner) {
        ProposalEntity proposal = proposals.findById(id).filter(p -> p.ownerId.equals(owner)).orElseThrow(() -> new IllegalArgumentException("Proposal is not visible"));
        if (!"DRAFT".equals(proposal.status)) return proposal;
        proposal.status = "PENDING";
        proposal.extractionStatus = "PENDING";
        String operationId = "extract-" + proposal.id + "-r1";
        try {
            outbox.save(new OutboxEventEntity(proposal.id, operationId, "EXTRACTION_REQUESTED",
                    json.writeValueAsString(java.util.Map.of("s3ObjectKey", proposal.documentKey, "documentRevision", 1))));
        } catch (JsonProcessingException error) {
            throw new IllegalStateException("Unable to serialize extraction request", error);
        }
        return proposal;
    }
    @Transactional FinancialAnalysis analyze(UUID id, String owner, FinancialInputs inputs) {
        ProposalEntity proposal = proposals.findById(id).filter(p -> p.ownerId.equals(owner)).orElseThrow(() -> new IllegalArgumentException("Proposal is not visible"));
        if (!"COMPLETED".equals(proposal.status)) throw new IllegalStateException("Dossier requires completed extraction");
        if (proposal.dossier != null) throw new IllegalStateException("Financial analysis has already been requested");
        FinancialAnalysis analysis = FinancialAnalysis.calculate(inputs);
        try {
            proposal.dossier = json.writeValueAsString(java.util.Map.of(
                    "disposableIncome", analysis.disposableIncome().toPlainString(),
                    "capacity", analysis.capacity().toPlainString(),
                    "debtToIncomeRatio", analysis.debtToIncomeRatio().toPlainString(),
                    "explanationStatus", "PENDING"));
            String payload = json.writeValueAsString(java.util.Map.of(
                    "capacity", analysis.capacity(),
                    "debtToIncomeRatio", analysis.debtToIncomeRatio()));
            String operationId = "explain-" + proposal.id + "-" + UUID.randomUUID();
            outbox.save(new OutboxEventEntity(proposal.id, operationId, "AI_ANALYSIS_REQUESTED", payload));
        } catch (JsonProcessingException error) {
            throw new IllegalStateException("Unable to serialize financial analysis", error);
        }
        return analysis;
    }
    @Transactional void decide(UUID id, String owner, String decision) {
        ProposalEntity proposal = proposals.findById(id).filter(p -> p.ownerId.equals(owner)).orElseThrow(() -> new IllegalArgumentException("Proposal is not visible"));
        if (!"COMPLETED".equals(proposal.status) || proposal.dossier == null) throw new IllegalStateException("Dossier is incomplete");
        if (!"APPROVED".equals(decision) && !"REJECTED".equals(decision)) throw new IllegalArgumentException("Invalid decision");
        proposal.decision = decision; proposal.decisionBy = owner;
    }
    @Transactional void archive(UUID id, String admin, String reason) {
        if (reason == null || reason.isBlank() || reason.length() > 512) throw new IllegalArgumentException("Archive reason must contain 1 to 512 characters");
        ProposalEntity proposal = proposals.findById(id).orElseThrow(() -> new IllegalArgumentException("Proposal does not exist"));
        proposal.archivedAt = java.time.Instant.now();
        proposal.archivedBy = admin;
        proposal.archiveReason = reason;
    }

    @Transactional(readOnly = true)
    void ensureVisible(UUID id, String owner) { visibleProposal(id, owner); }

    @Transactional
    void recordBureauResult(UUID id, String owner, BureauResult result) {
        ProposalEntity proposal = visibleProposal(id, owner);
        proposal.bureauStatus = result.status();
        proposal.bureauReference = result.reference();
    }

    private ProposalEntity visibleProposal(UUID id, String owner) {
        return proposals.findById(id)
                .filter(proposal -> proposal.ownerId.equals(owner))
                .orElseThrow(ProposalNotVisibleException::new);
    }
}
