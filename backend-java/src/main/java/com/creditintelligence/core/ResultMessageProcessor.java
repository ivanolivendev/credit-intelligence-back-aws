package com.creditintelligence.core;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import java.util.UUID;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
class ResultMessageProcessor {
    private final ProposalRepository proposals;
    private final ProcessedResultRepository processed;
    private final ObjectMapper json;

    ResultMessageProcessor(ProposalRepository proposals, ProcessedResultRepository processed, ObjectMapper json) {
        this.proposals = proposals;
        this.processed = processed;
        this.json = json;
    }

    @Transactional
    public void apply(String body) {
        try {
            JsonNode result = json.readTree(body);
            String operation = result.required("operationId").asText();
            if (processed.existsById(operation)) return;
            String type = result.required("type").asText();
            JsonNode payload = result.required("payload");
            if ("EXTRACTION_RESULT".equals(type)) {
                ProposalEntity proposal = proposals.findById(UUID.fromString(result.required("proposalId").asText())).orElseThrow();
                if ("SUCCESS".equals(payload.path("status").asText())) {
                    String[] financialFields = {"monthlyIncome", "monthlyExpenses", "monthlyObligations", "requestedInstallment"};
                    ObjectNode extracted = json.createObjectNode();
                    for (String field : financialFields) {
                        JsonNode value = payload.get(field);
                        if (value == null || !value.isNumber() || value.decimalValue().signum() < 0) {
                            throw new IllegalArgumentException("Successful extraction is missing a valid financial field");
                        }
                        extracted.set(field, value);
                    }
                    proposal.extractedData = json.writeValueAsString(extracted);
                    proposal.status = "COMPLETED";
                    proposal.extractionStatus = "COMPLETED";
                    proposal.extractionErrorCode = null;
                } else {
                    proposal.extractionStatus = "FAILED";
                    proposal.extractionErrorCode = payload.path("errorCode").asText("EXTRACTION_FAILED");
                    proposal.extractedData = null;
                }
            } else if ("AI_ANALYSIS_RESULT".equals(type)) {
                ProposalEntity proposal = proposals.findById(UUID.fromString(result.required("proposalId").asText())).orElseThrow();
                if (proposal.dossier == null) throw new IllegalStateException("Financial analysis must exist before its explanation");
                ObjectNode dossier = (ObjectNode) json.readTree(proposal.dossier);
                String explanation = payload.path("explanation").asText("").trim();
                if ("SUCCESS".equals(payload.path("status").asText()) && !explanation.isEmpty()) {
                    dossier.put("explanation", explanation);
                    dossier.put("explanationStatus", "AVAILABLE");
                } else {
                    dossier.put("explanation", "Explanation unavailable");
                    dossier.put("explanationStatus", "UNAVAILABLE");
                }
                proposal.dossier = json.writeValueAsString(dossier);
            } else {
                throw new IllegalArgumentException("Unsupported result message type");
            }
            processed.save(new ProcessedResultEntity(operation));
        } catch (Exception error) {
            throw new IllegalArgumentException("Invalid result message", error);
        }
    }
}
