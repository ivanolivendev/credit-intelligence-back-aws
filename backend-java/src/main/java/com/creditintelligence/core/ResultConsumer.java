package com.creditintelligence.core;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import software.amazon.awssdk.services.sqs.SqsClient;
import software.amazon.awssdk.services.sqs.model.DeleteMessageRequest;
import software.amazon.awssdk.services.sqs.model.ReceiveMessageRequest;

@Component
@ConditionalOnProperty(name = "app.sqs.results-url")
class ResultConsumer {
    private final ResultMessageProcessor processor;
    private final SqsClient sqs;
    @Value("${app.sqs.results-url}") String queueUrl;

    ResultConsumer(ResultMessageProcessor processor, SqsClient sqs) {
        this.processor = processor;
        this.sqs = sqs;
    }

    @Scheduled(fixedDelayString = "${app.results.poll-ms:1000}")
    void poll() {
        var messages = sqs.receiveMessage(ReceiveMessageRequest.builder()
                .queueUrl(queueUrl)
                .messageAttributeNames("All")
                .maxNumberOfMessages(10)
                .waitTimeSeconds(1)
                .build()).messages();
        for (var message : messages) {
            processor.apply(message.body());
            sqs.deleteMessage(DeleteMessageRequest.builder()
                    .queueUrl(queueUrl)
                    .receiptHandle(message.receiptHandle())
                    .build());
        }
    }
}
