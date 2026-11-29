package com.creditintelligence.core;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.math.BigDecimal;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import software.amazon.awssdk.services.sqs.SqsClient;
import software.amazon.awssdk.services.sqs.model.SendMessageRequest;

class AiAnalysisOutboxTest {
    private final ObjectMapper json = new ObjectMapper();

    @Test
    void stores_calculation_and_emits_ai_request_without_waiting_for_model() throws Exception {
        ProposalRepository proposals = mock(ProposalRepository.class);
        OutboxRepository outbox = mock(OutboxRepository.class);
        ProposalEntity proposal = completedProposal();
        when(proposals.findById(proposal.id)).thenReturn(Optional.of(proposal));
        PersistentProposalService service = new PersistentProposalService(proposals, outbox, json);

        FinancialAnalysis analysis = service.analyze(proposal.id, "analyst-1",
                new FinancialInputs(new BigDecimal("5000"), new BigDecimal("1200"), new BigDecimal("800"), new BigDecimal("1000")));

        assertThat(analysis.capacity()).isEqualByComparingTo("2000.00");
        JsonNode dossier = json.readTree(proposal.dossier);
        assertThat(dossier.path("explanationStatus").asText()).isEqualTo("PENDING");
        ArgumentCaptor<OutboxEventEntity> event = ArgumentCaptor.forClass(OutboxEventEntity.class);
        verify(outbox).save(event.capture());
        assertThat(event.getValue().eventType).isEqualTo("AI_ANALYSIS_REQUESTED");
        JsonNode payload = json.readTree(event.getValue().payload);
        assertThat(payload.path("capacity").decimalValue()).isEqualByComparingTo("2000.00");
        assertThat(payload.path("debtToIncomeRatio").decimalValue()).isEqualByComparingTo("0.3600");
    }

    @Test
    void relay_preserves_event_type_and_adds_correlation_id() throws Exception {
        OutboxRepository outbox = mock(OutboxRepository.class);
        SqsClient sqs = mock(SqsClient.class);
        OutboxEventEntity event = new OutboxEventEntity(UUID.randomUUID(), "explain-op-1", "AI_ANALYSIS_REQUESTED",
                "{\"capacity\":2000,\"debtToIncomeRatio\":0.36}");
        when(outbox.findByPublishedAtIsNull()).thenReturn(java.util.List.of(event));
        SqsOutboxRelay relay = new SqsOutboxRelay(outbox, sqs, json);
        relay.queueUrl = "https://sqs.us-east-2.amazonaws.com/123/requests";

        relay.relay();

        ArgumentCaptor<SendMessageRequest> message = ArgumentCaptor.forClass(SendMessageRequest.class);
        verify(sqs).sendMessage(message.capture());
        JsonNode envelope = json.readTree(message.getValue().messageBody());
        assertThat(envelope.path("type").asText()).isEqualTo("AI_ANALYSIS_REQUESTED");
        assertThat(envelope.path("correlationId").asText()).isEqualTo(event.id.toString());
    }

    @Test
    void result_consumer_stores_explanation_without_changing_human_decision_or_proposal_status() throws Exception {
        ProposalRepository proposals = mock(ProposalRepository.class);
        ProcessedResultRepository processed = mock(ProcessedResultRepository.class);
        SqsClient sqs = mock(SqsClient.class);
        ProposalEntity proposal = completedProposal();
        proposal.decision = null;
        proposal.dossier = "{\"capacity\":\"2000.00\",\"explanationStatus\":\"PENDING\"}";
        when(proposals.findById(proposal.id)).thenReturn(Optional.of(proposal));
        when(processed.existsById("explain-op-1")).thenReturn(false);
        ResultConsumer consumer = new ResultConsumer(proposals, processed, sqs, json);

        consumer.apply("""
                {"schemaVersion":"1","messageId":"result-1","proposalId":"%s","operationId":"explain-op-1","correlationId":"corr-1","type":"AI_ANALYSIS_RESULT","payload":{"status":"SUCCESS","explanation":"Capacity is positive."}}
                """.formatted(proposal.id));

        assertThat(proposal.status).isEqualTo("COMPLETED");
        assertThat(proposal.decision).isNull();
        JsonNode dossier = json.readTree(proposal.dossier);
        assertThat(dossier.path("explanation").asText()).isEqualTo("Capacity is positive.");
        assertThat(dossier.path("explanationStatus").asText()).isEqualTo("AVAILABLE");
        verify(processed).save(any(ProcessedResultEntity.class));
    }

    @Test
    void unavailable_model_result_keeps_calculation_and_records_explanation_status() throws Exception {
        ProposalRepository proposals = mock(ProposalRepository.class);
        ProcessedResultRepository processed = mock(ProcessedResultRepository.class);
        ProposalEntity proposal = completedProposal();
        proposal.dossier = "{\"capacity\":\"2000.00\",\"explanationStatus\":\"PENDING\"}";
        when(proposals.findById(proposal.id)).thenReturn(Optional.of(proposal));
        when(processed.existsById("explain-op-failure")).thenReturn(false);
        ResultConsumer consumer = new ResultConsumer(proposals, processed, mock(SqsClient.class), json);

        consumer.apply("""
                {"schemaVersion":"1","messageId":"result-2","proposalId":"%s","operationId":"explain-op-failure","correlationId":"corr-2","type":"AI_ANALYSIS_RESULT","payload":{"status":"FAILURE","errorCode":"EXPLANATION_UNAVAILABLE"}}
                """.formatted(proposal.id));

        JsonNode dossier = json.readTree(proposal.dossier);
        assertThat(dossier.path("capacity").asText()).isEqualTo("2000.00");
        assertThat(dossier.path("explanationStatus").asText()).isEqualTo("UNAVAILABLE");
        assertThat(dossier.path("explanation").asText()).isEqualTo("Explanation unavailable");
        assertThat(proposal.status).isEqualTo("COMPLETED");
    }

    private ProposalEntity completedProposal() {
        ProposalEntity proposal = new ProposalEntity("analyst-1", "synthetic/document.pdf");
        proposal.status = "COMPLETED";
        return proposal;
    }
}
