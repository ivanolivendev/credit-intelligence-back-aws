package com.creditintelligence.core;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import java.util.UUID;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;
import software.amazon.awssdk.services.sqs.SqsClient;
import software.amazon.awssdk.services.sqs.model.DeleteMessageRequest;
import software.amazon.awssdk.services.sqs.model.ReceiveMessageRequest;

@Component
@ConditionalOnProperty(name = "app.sqs.results-url")
class ResultConsumer {
    private final ProposalRepository proposals; private final ProcessedResultRepository processed; private final SqsClient sqs; private final ObjectMapper json;
    @org.springframework.beans.factory.annotation.Value("${app.sqs.results-url}") String queueUrl;
    ResultConsumer(ProposalRepository proposals, ProcessedResultRepository processed, SqsClient sqs, ObjectMapper json) { this.proposals = proposals; this.processed = processed; this.sqs = sqs; this.json = json; }
    @Scheduled(fixedDelayString = "${app.results.poll-ms:1000}") @Transactional
    void poll() { sqs.receiveMessage(ReceiveMessageRequest.builder().queueUrl(queueUrl).messageAttributeNames("All").maxNumberOfMessages(10).waitTimeSeconds(1).build()).messages().forEach(message -> { apply(message.body()); sqs.deleteMessage(DeleteMessageRequest.builder().queueUrl(queueUrl).receiptHandle(message.receiptHandle()).build()); }); }
    void apply(String body) {
        try {
            JsonNode result = json.readTree(body);
            String operation = result.required("operationId").asText();
            if (processed.existsById(operation)) return;
            String type = result.required("type").asText();
            JsonNode payload = result.required("payload");
            if ("EXTRACTION_RESULT".equals(type)) {
                if ("SUCCESS".equals(payload.path("status").asText())) {
                    ProposalEntity proposal = proposals.findById(UUID.fromString(result.required("proposalId").asText())).orElseThrow();
                    proposal.status = "COMPLETED";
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
