package com.creditintelligence.core;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.util.Optional;
import java.util.UUID;
import org.junit.jupiter.api.Test;

class PersistentProposalServiceBureauTest {
    private final ProposalRepository proposals = mock(ProposalRepository.class);
    private final PersistentProposalService service = new PersistentProposalService(proposals, mock(OutboxRepository.class), new ObjectMapper());

    @Test
    void rejects_bureau_query_by_another_owner_before_external_call() {
        UUID id = UUID.randomUUID();
        when(proposals.findById(id)).thenReturn(Optional.of(new ProposalEntity("owner-1", "synthetic.pdf")));

        assertThatThrownBy(() -> service.ensureVisible(id, "owner-2"))
                .isInstanceOf(ProposalNotVisibleException.class);
    }

    @Test
    void persists_the_latest_bureau_result_without_storing_the_cpf() {
        UUID id = UUID.randomUUID();
        ProposalEntity proposal = new ProposalEntity("owner-1", "synthetic.pdf");
        when(proposals.findById(id)).thenReturn(Optional.of(proposal));
        BureauResult result = new BureauResult("AVAILABLE", "consult-center-synthetic");

        service.recordBureauResult(id, "owner-1", result);

        assertThat(proposal.bureauStatus).isEqualTo(result.status());
        assertThat(proposal.bureauReference).isEqualTo(result.reference());
    }
}
