package com.creditintelligence.core;

import java.util.Map;
import java.security.Principal;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/proposals")
public class ProposalController {
    private final PersistentProposalService proposals;
    private final CreditBureauPort bureau;
    ProposalController(PersistentProposalService proposals, CreditBureauPort bureau) { this.proposals = proposals; this.bureau = bureau; }
    @PostMapping @ResponseStatus(HttpStatus.CREATED)
    Map<String, String> create(Principal principal, @RequestHeader(value = "X-Analyst", required = false) String analystHeader, @RequestBody CreateProposal request) {
        ProposalEntity proposal = proposals.create(analyst(principal, analystHeader), request.documentKey());
        return Map.of("proposalId", proposal.id.toString(), "status", proposal.status);
    }
    @PostMapping("/{proposalId}/submit") @ResponseStatus(HttpStatus.ACCEPTED)
    Map<String, String> submit(@PathVariable String proposalId, Principal principal, @RequestHeader(value = "X-Analyst", required = false) String analystHeader) {
        proposals.submit(java.util.UUID.fromString(proposalId), analyst(principal, analystHeader));
        return Map.of("proposalId", proposalId, "status", "PENDING");
    }
    @PostMapping("/{proposalId}/analyze")
    Map<String, Object> analyze(@PathVariable String proposalId, Principal principal, @RequestHeader(value = "X-Analyst", required = false) String analystHeader, @RequestBody FinancialInputs inputs) {
        FinancialAnalysis analysis = proposals.analyze(java.util.UUID.fromString(proposalId), analyst(principal, analystHeader), inputs);
        java.util.Map<String, Object> response = new java.util.LinkedHashMap<>(); response.put("capacity", analysis.capacity()); response.put("debtToIncomeRatio", analysis.debtToIncomeRatio()); response.put("decision", null); return response;
    }
    @PostMapping("/{proposalId}/bureau")
    @ResponseStatus(HttpStatus.ACCEPTED)
    BureauResult bureau(@PathVariable String proposalId, Principal principal, @RequestHeader(value = "X-Analyst", required = false) String analystHeader, @RequestBody BureauConsultation request) {
        java.util.UUID id = java.util.UUID.fromString(proposalId);
        String owner = analyst(principal, analystHeader);
        proposals.ensureVisible(id, owner);
        BureauResult result = bureau.consult(request.cpf());
        proposals.recordBureauResult(id, owner, result);
        return result;
    }
    @PostMapping("/{proposalId}/decision")
    @ResponseStatus(HttpStatus.OK)
    void decide(@PathVariable String proposalId, Principal principal, @RequestHeader(value = "X-Analyst", required = false) String analystHeader, @RequestBody Decision request) { proposals.decide(java.util.UUID.fromString(proposalId), analyst(principal, analystHeader), request.decision()); }
    @PostMapping("/{proposalId}/archive")
    @ResponseStatus(HttpStatus.OK)
    void archive(@PathVariable String proposalId, Principal principal, @RequestHeader(value = "X-Analyst", required = false) String analystHeader, @RequestBody Archive request) { proposals.archive(java.util.UUID.fromString(proposalId), analyst(principal, analystHeader), request.reason()); }
    private String analyst(Principal principal, String analystHeader) {
        if (principal != null && principal.getName() != null && !principal.getName().isBlank()) return principal.getName();
        if (analystHeader != null && !analystHeader.isBlank()) return analystHeader;
        throw new IllegalArgumentException("Authenticated analyst is required");
    }
    record CreateProposal(String documentKey) { }
    record BureauConsultation(String cpf) { }
    record Decision(String decision) { }
    record Archive(String reason) { }
}
