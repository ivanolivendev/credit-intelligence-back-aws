package com.creditintelligence.core;

import java.time.Instant;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;
import software.amazon.awssdk.services.sqs.SqsClient;
import software.amazon.awssdk.services.sqs.model.SendMessageRequest;

@Component
@ConditionalOnProperty(name = "app.sqs.requests-url")
class SqsOutboxRelay {
    private final OutboxRepository outbox; private final SqsClient sqs;
    @org.springframework.beans.factory.annotation.Value("${app.sqs.requests-url}") String queueUrl;
    SqsOutboxRelay(OutboxRepository outbox, SqsClient sqs) { this.outbox = outbox; this.sqs = sqs; }
    @Scheduled(fixedDelayString = "${app.outbox.poll-ms:1000}") @Transactional
    void relay() { for (OutboxEventEntity event : outbox.findByPublishedAtIsNull()) { sqs.sendMessage(SendMessageRequest.builder().queueUrl(queueUrl).messageBody("{\"schemaVersion\":\"1\",\"messageId\":\"" + event.id + "\",\"proposalId\":\"" + event.proposalId + "\",\"operationId\":\"" + event.operationId + "\",\"type\":\"EXTRACTION_REQUESTED\",\"payload\":" + event.payload + "}").build()); event.publishedAt = Instant.now(); } }
}
