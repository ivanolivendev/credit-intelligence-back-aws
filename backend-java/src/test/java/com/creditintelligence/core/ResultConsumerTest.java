package com.creditintelligence.core;

import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import org.junit.jupiter.api.Test;
import org.mockito.InOrder;
import org.springframework.test.util.ReflectionTestUtils;
import software.amazon.awssdk.services.sqs.SqsClient;
import software.amazon.awssdk.services.sqs.model.DeleteMessageRequest;
import software.amazon.awssdk.services.sqs.model.Message;
import software.amazon.awssdk.services.sqs.model.ReceiveMessageRequest;
import software.amazon.awssdk.services.sqs.model.ReceiveMessageResponse;

class ResultConsumerTest {
    private final ResultMessageProcessor processor = mock(ResultMessageProcessor.class);
    private final SqsClient sqs = mock(SqsClient.class);
    private final ResultConsumer consumer = new ResultConsumer(processor, sqs);

    ResultConsumerTest() {
        ReflectionTestUtils.setField(consumer, "queueUrl", "https://sqs.example.test/results");
        when(sqs.receiveMessage(any(ReceiveMessageRequest.class))).thenReturn(ReceiveMessageResponse.builder()
                .messages(Message.builder().body("synthetic-result").receiptHandle("synthetic-receipt").build())
                .build());
    }

    @Test
    void deletes_message_only_after_transactional_processing_returns() {
        consumer.poll();

        InOrder order = inOrder(processor, sqs);
        order.verify(processor).apply("synthetic-result");
        order.verify(sqs).deleteMessage(any(DeleteMessageRequest.class));
    }

    @Test
    void retains_message_when_processing_fails() {
        org.mockito.Mockito.doThrow(new IllegalStateException("database commit failed"))
                .when(processor).apply("synthetic-result");

        assertThatThrownBy(consumer::poll).isInstanceOf(IllegalStateException.class);

        verify(sqs, never()).deleteMessage(any(DeleteMessageRequest.class));
    }
}
