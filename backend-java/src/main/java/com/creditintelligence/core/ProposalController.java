package com.creditintelligence.core;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.security.Principal;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.UUID;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.security.authentication.AnonymousAuthenticationToken;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.beans.factory.annotation.Autowired;

@RestController
@RequestMapping("/proposals")
public class ProposalController {
    private final PersistentProposalService proposals;
    private final CreditBureauPort bureau;
    private final DocumentStorage documents;
    private final ObjectMapper json;

    @Autowired
    ProposalController(PersistentProposalService proposals, CreditBureauPort bureau, DocumentStorage documents, ObjectMapper json) {
        this.proposals = proposals;
        this.bureau = bureau;
        this.documents = documents;
        this.json = json;
    }

    ProposalController(PersistentProposalService proposals, CreditBureauPort bureau) {
        this(proposals, bureau, null, new ObjectMapper());
    }

    @PostMapping @ResponseStatus(HttpStatus.CREATED)
    Map<String, String> create(Principal principal, @RequestHeader(value = "X-Analyst", required = false) String analystHeader,
                               @RequestBody CreateProposal request) {
        Authentication authentication = SecurityContextHolder.getContext().getAuthentication();
        if (authentication != null && authentication.isAuthenticated() && !(authentication instanceof AnonymousAuthenticationToken)) {
            throw new InvalidDocumentException();
        }
        ProposalEntity proposal = proposals.create(analyst(principal, analystHeader), request.documentKey());
        return Map.of("proposalId", proposal.id.toString(), "status", proposal.status);
    }

    @PostMapping("/uploads") @ResponseStatus(HttpStatus.CREATED)
    UploadResponse createUpload(Principal principal, @RequestHeader(value = "X-Analyst", required = false) String analystHeader,
                                @RequestBody UploadRequest request) {
        if (request.fileName() == null || request.fileName().length() > 255
                || !request.fileName().toLowerCase(java.util.Locale.ROOT).endsWith(".pdf")
                || !"application/pdf".equalsIgnoreCase(request.contentType())) throw new InvalidDocumentException();
        UUID id = UUID.randomUUID();
        String key = documents.newKey(id);
        String uploadUrl = documents.createUploadUrl(key);
        ProposalEntity proposal = proposals.create(analyst(principal, analystHeader), id, key);
        return new UploadResponse(id.toString(), proposal.status, key, uploadUrl, 300);
    }

    @GetMapping
    Map<String, Object> list(Principal principal, @RequestHeader(value = "X-Analyst", required = false) String analystHeader,
                             @RequestParam(defaultValue = "0") int page, @RequestParam(defaultValue = "20") int size) {
        if (page < 0 || size < 1 || size > 100) throw new InvalidQueryException();
        String owner = analyst(principal, analystHeader);
        Page<ProposalEntity> result = proposals.list(owner, isAdmin(), PageRequest.of(page, size));
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("items", result.getContent().stream().map(proposal -> view(proposal, false)).toList());
        body.put("page", result.getNumber());
        body.put("size", result.getSize());
        body.put("totalElements", result.getTotalElements());
        body.put("totalPages", result.getTotalPages());
        return body;
    }

    @GetMapping("/{proposalId}")
    Map<String, Object> get(@PathVariable String proposalId, Principal principal,
                            @RequestHeader(value = "X-Analyst", required = false) String analystHeader) {
        return view(proposals.get(UUID.fromString(proposalId), analyst(principal, analystHeader), isAdmin()), true);
    }

    @PostMapping("/{proposalId}/submit") @ResponseStatus(HttpStatus.ACCEPTED)
    Map<String, String> submit(@PathVariable String proposalId, Principal principal,
                               @RequestHeader(value = "X-Analyst", required = false) String analystHeader) {
        UUID id = UUID.fromString(proposalId);
        ProposalEntity proposal = proposals.get(id, analyst(principal, analystHeader), isAdmin());
        documents.verifyUploadedPdf(proposal.documentKey);
        ProposalEntity submitted = proposals.submit(id, analyst(principal, analystHeader));
        return Map.of("proposalId", proposalId, "status", submitted.status, "extractionStatus", submitted.extractionStatus);
    }

    @PostMapping("/{proposalId}/analyze")
    Map<String, Object> analyze(@PathVariable String proposalId, Principal principal,
                                @RequestHeader(value = "X-Analyst", required = false) String analystHeader,
                                @RequestBody FinancialInputs inputs) {
        FinancialAnalysis analysis = proposals.analyze(UUID.fromString(proposalId), analyst(principal, analystHeader), inputs);
        Map<String, Object> response = new LinkedHashMap<>();
        response.put("capacity", analysis.capacity());
        response.put("debtToIncomeRatio", analysis.debtToIncomeRatio());
        response.put("decision", null);
        response.put("explanationStatus", "PENDING");
        return response;
    }

    @PostMapping("/{proposalId}/bureau") @ResponseStatus(HttpStatus.ACCEPTED)
    BureauResult bureau(@PathVariable String proposalId, Principal principal,
                        @RequestHeader(value = "X-Analyst", required = false) String analystHeader,
                        @RequestBody BureauConsultation request) {
        UUID id = UUID.fromString(proposalId);
        String owner = analyst(principal, analystHeader);
        proposals.ensureVisible(id, owner);
        BureauResult result = bureau.consult(request.cpf());
        proposals.recordBureauResult(id, owner, result);
        return result;
    }

    @PostMapping("/{proposalId}/decision") @ResponseStatus(HttpStatus.OK)
    void decide(@PathVariable String proposalId, Principal principal,
                @RequestHeader(value = "X-Analyst", required = false) String analystHeader,
                @RequestBody Decision request) {
        proposals.decide(UUID.fromString(proposalId), analyst(principal, analystHeader), request.decision());
    }

    @PostMapping("/{proposalId}/archive") @ResponseStatus(HttpStatus.OK)
    void archive(@PathVariable String proposalId, Principal principal,
                 @RequestHeader(value = "X-Analyst", required = false) String analystHeader,
                 @RequestBody Archive request) {
        proposals.archive(UUID.fromString(proposalId), analyst(principal, analystHeader), request.reason());
    }

    private Map<String, Object> view(ProposalEntity proposal, boolean includeDossier) {
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("proposalId", proposal.id.toString());
        body.put("status", proposal.status);
        body.put("extractionStatus", proposal.extractionStatus);
        body.put("extractionErrorCode", proposal.extractionErrorCode);
        body.put("analysisStatus", analysisStatus(proposal.dossier));
        body.put("createdAt", proposal.createdAt);
        body.put("bureau", proposal.bureauStatus == null ? null : Map.of("status", proposal.bureauStatus, "reference", proposal.bureauReference));
        if (includeDossier) {
            try {
                body.put("extractedData", proposal.extractedData == null ? null : json.readTree(proposal.extractedData));
                body.put("dossier", proposal.dossier == null ? null : json.readTree(proposal.dossier));
            } catch (java.io.IOException error) {
                throw new IllegalStateException("Stored dossier is invalid", error);
            }
        }
        body.put("decision", proposal.decision);
        body.put("archivedAt", proposal.archivedAt);
        return body;
    }

    private String analysisStatus(String dossier) {
        if (dossier == null) return "NOT_STARTED";
        try {
            String explanation = json.readTree(dossier).path("explanationStatus").asText("PENDING");
            return switch (explanation) {
                case "AVAILABLE" -> "COMPLETED";
                case "UNAVAILABLE" -> "FAILED";
                default -> "PENDING";
            };
        } catch (java.io.IOException error) {
            throw new IllegalStateException("Stored dossier is invalid", error);
        }
    }

    private boolean isAdmin() {
        Authentication authentication = SecurityContextHolder.getContext().getAuthentication();
        return authentication != null && authentication.getAuthorities().stream().anyMatch(authority -> "ROLE_ADMIN".equals(authority.getAuthority()));
    }

    private String analyst(Principal principal, String analystHeader) {
        if (principal != null && principal.getName() != null && !principal.getName().isBlank()) return principal.getName();
        if (analystHeader != null && !analystHeader.isBlank()) return analystHeader;
        throw new IllegalArgumentException("Authenticated analyst is required");
    }

    record CreateProposal(String documentKey) { }
    record UploadRequest(String fileName, String contentType) { }
    record UploadResponse(String proposalId, String status, String documentKey, String uploadUrl, int expiresInSeconds) { }
    record BureauConsultation(String cpf) { }
    record Decision(String decision) { }
    record Archive(String reason) { }
}

class InvalidQueryException extends RuntimeException { }
