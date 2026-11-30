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
    void rejects_bureau_result_access_by_another_owner() {
        UUID id = UUID.randomUUID();
        when(proposals.findById(id)).thenReturn(Optional.of(new ProposalEntity("owner-1", "synthetic.pdf")));

        assertThatThrownBy(() -> service.bureauResult(id, "owner-2"))
                .isInstanceOf(ProposalNotVisibleException.class);
    }

    @Test
    void persists_and_reuses_the_existing_bureau_reference() {
        UUID id = UUID.randomUUID();
        ProposalEntity proposal = new ProposalEntity("owner-1", "synthetic.pdf");
        when(proposals.findById(id)).thenReturn(Optional.of(proposal));
        BureauResult result = new BureauResult("AVAILABLE", "consult-center-synthetic");

        service.recordBureauResult(id, "owner-1", result);

        assertThat(service.bureauResult(id, "owner-1")).contains(result);
    }
}
