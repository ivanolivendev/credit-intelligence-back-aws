package com.creditintelligence.core;

import java.time.Instant;
import java.util.Map;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;
import software.amazon.awssdk.services.sqs.SqsClient;
import software.amazon.awssdk.services.sqs.model.SendMessageRequest;

@Component
@ConditionalOnProperty(name = "app.sqs.requests-url")
class SqsOutboxRelay {
    private final OutboxRepository outbox; private final SqsClient sqs; private final ObjectMapper json;
    @org.springframework.beans.factory.annotation.Value("${app.sqs.requests-url}") String queueUrl;
    SqsOutboxRelay(OutboxRepository outbox, SqsClient sqs, ObjectMapper json) { this.outbox = outbox; this.sqs = sqs; this.json = json; }
    @Scheduled(fixedDelayString = "${app.outbox.poll-ms:1000}") @Transactional
    void relay() {
        for (OutboxEventEntity event : outbox.findByPublishedAtIsNull()) {
            try {
                String body = json.writeValueAsString(Map.of(
                        "schemaVersion", "1",
                        "messageId", event.id.toString(),
                        "proposalId", event.proposalId.toString(),
                        "operationId", event.operationId,
                        "correlationId", event.id.toString(),
                        "type", event.eventType,
                        "payload", json.readTree(event.payload)));
                sqs.sendMessage(SendMessageRequest.builder().queueUrl(queueUrl).messageBody(body).build());
                event.publishedAt = Instant.now();
            } catch (JsonProcessingException error) {
                throw new IllegalArgumentException("Outbox event contains invalid JSON", error);
            }
        }
    }
}
