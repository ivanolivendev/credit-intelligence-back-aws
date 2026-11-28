package com.creditintelligence.core;

import java.util.Map;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/proposals")
public class ProposalController {
    private final PersistentProposalService proposals;
    private final CreditBureauPort bureau;
    ProposalController(PersistentProposalService proposals, CreditBureauPort bureau) { this.proposals = proposals; this.bureau = bureau; }
    @PostMapping @ResponseStatus(HttpStatus.CREATED)
    Map<String, String> create(@RequestHeader("X-Analyst") String analyst, @RequestBody CreateProposal request) {
        ProposalEntity proposal = proposals.create(analyst, request.documentKey());
        return Map.of("proposalId", proposal.id.toString(), "status", proposal.status);
    }
    @PostMapping("/{proposalId}/submit") @ResponseStatus(HttpStatus.ACCEPTED)
    Map<String, String> submit(@PathVariable String proposalId, @RequestHeader("X-Analyst") String analyst) {
        proposals.submit(java.util.UUID.fromString(proposalId), analyst);
        return Map.of("proposalId", proposalId, "status", "PENDING");
    }
    @PostMapping("/{proposalId}/analyze")
    Map<String, Object> analyze(@PathVariable String proposalId, @RequestHeader("X-Analyst") String analyst, @RequestBody FinancialInputs inputs) {
        FinancialAnalysis analysis = proposals.analyze(java.util.UUID.fromString(proposalId), analyst, inputs);
        java.util.Map<String, Object> response = new java.util.LinkedHashMap<>(); response.put("capacity", analysis.capacity()); response.put("debtToIncomeRatio", analysis.debtToIncomeRatio()); response.put("decision", null); return response;
    }
    @PostMapping("/{proposalId}/bureau")
    @ResponseStatus(HttpStatus.ACCEPTED)
    BureauResult bureau(@PathVariable String proposalId) { return bureau.consult(proposalId); }
    @PostMapping("/{proposalId}/decision")
    @ResponseStatus(HttpStatus.OK)
    void decide(@PathVariable String proposalId, @RequestHeader("X-Analyst") String analyst, @RequestBody Decision request) { proposals.decide(java.util.UUID.fromString(proposalId), analyst, request.decision()); }
    record CreateProposal(String documentKey) { }
    record Decision(String decision) { }
}
