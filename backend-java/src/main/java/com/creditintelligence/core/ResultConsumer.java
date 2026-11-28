package com.creditintelligence.core;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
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
    void poll() { sqs.receiveMessage(ReceiveMessageRequest.builder().queueUrl(queueUrl).maxNumberOfMessages(10).waitTimeSeconds(1).build()).messages().forEach(message -> { apply(message.body()); sqs.deleteMessage(DeleteMessageRequest.builder().queueUrl(queueUrl).receiptHandle(message.receiptHandle()).build()); }); }
    void apply(String body) {
        try { JsonNode result = json.readTree(body); String operation = result.required("operationId").asText(); if (processed.existsById(operation)) return; if ("SUCCESS".equals(result.path("payload").path("status").asText())) { ProposalEntity proposal = proposals.findById(UUID.fromString(result.required("proposalId").asText())).orElseThrow(); proposal.status = "COMPLETED"; } processed.save(new ProcessedResultEntity(operation)); } catch (Exception error) { throw new IllegalArgumentException("Invalid extraction result", error); }
    }
}
