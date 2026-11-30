package com.creditintelligence.core;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;
import org.junit.jupiter.api.Test;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

class ProposalControllerRestTest {
    private final PersistentProposalService proposals = mock(PersistentProposalService.class);
    private static final String PROPOSAL_ID = "00000000-0000-0000-0000-000000000001";
    private static final String COMPLETE_CPF = "11144477735";
    private static final String CLEAN_CPF = "52998224725";
    private static final String UNAVAILABLE_CPF = "50250250284";
    private final CreditBureauPort bureau = mock(CreditBureauPort.class);
    private final MockMvc api = MockMvcBuilders.standaloneSetup(new ProposalController(proposals, bureau)).setControllerAdvice(new ApiErrors()).addFilters(new CorrelationIdFilter()).build();

    ProposalControllerRestTest() {
        when(bureau.consult(anyString())).thenAnswer(invocation -> {
            if (invocation.getArgument(0).equals(UNAVAILABLE_CPF)) throw new BureauUnavailableException();
            return new BureauResult("AVAILABLE", "consult-center-4042");
        });
    }

    @Test void accepts_sandbox_bureau_request_and_persists_reference() throws Exception {
        api.perform(post("/proposals/" + PROPOSAL_ID + "/bureau").header("X-Analyst", "analyst-1")
                        .contentType("application/json").content("{\"cpf\":\"" + COMPLETE_CPF + "\"}"))
                .andExpect(status().isAccepted());
        verify(bureau).consult(COMPLETE_CPF);
        verify(proposals).recordBureauResult(java.util.UUID.fromString(PROPOSAL_ID), "analyst-1", new BureauResult("AVAILABLE", "consult-center-4042"));
    }

    @Test void forwards_the_selected_clean_sandbox_cpf() throws Exception {
        api.perform(post("/proposals/" + PROPOSAL_ID + "/bureau").header("X-Analyst", "analyst-1")
                        .contentType("application/json").content("{\"cpf\":\"" + CLEAN_CPF + "\"}"))
                .andExpect(status().isAccepted());
        verify(bureau).consult(CLEAN_CPF);
    }

    @Test void maps_the_selected_unavailable_sandbox_cpf_to_503() throws Exception {
        api.perform(post("/proposals/" + PROPOSAL_ID + "/bureau").header("X-Analyst", "analyst-1")
                        .contentType("application/json").content("{\"cpf\":\"" + UNAVAILABLE_CPF + "\"}"))
                .andExpect(status().isServiceUnavailable());
        verify(bureau).consult(UNAVAILABLE_CPF);
    }

    @Test void hides_proposals_owned_by_another_analyst_before_bureau_call() throws Exception {
        java.util.UUID id = java.util.UUID.fromString(PROPOSAL_ID);
        doThrow(new ProposalNotVisibleException()).when(proposals).ensureVisible(id, "analyst-2");

        api.perform(post("/proposals/" + PROPOSAL_ID + "/bureau").header("X-Analyst", "analyst-2")
                        .contentType("application/json").content("{\"cpf\":\"" + COMPLETE_CPF + "\"}"))
                .andExpect(status().isNotFound());

        org.mockito.Mockito.verifyNoInteractions(bureau);
    }
    @Test void exposes_analysis_without_automatic_decision() throws Exception { when(proposals.analyze(any(), anyString(), any())).thenReturn(new FinancialAnalysis(new java.math.BigDecimal("3000.00"), new java.math.BigDecimal("2000.00"), new java.math.BigDecimal("0.3600"), null)); api.perform(post("/proposals/00000000-0000-0000-0000-000000000001/analyze").header("X-Analyst", "a").contentType("application/json").content("{\"monthlyIncome\":5000,\"monthlyExpenses\":1200,\"monthlyObligations\":800,\"requestedInstallment\":1000}")).andExpect(status().isOk()).andExpect(jsonPath("$.decision").value(org.hamcrest.Matchers.nullValue())); }
    @Test void delegates_human_decision() throws Exception { api.perform(post("/proposals/00000000-0000-0000-0000-000000000001/decision").header("X-Analyst", "a").contentType("application/json").content("{\"decision\":\"APPROVED\"}")).andExpect(status().isOk()); verify(proposals).decide(any(), eq("a"), eq("APPROVED")); }
    @Test void delegates_administrative_archive_with_reason() throws Exception { api.perform(post("/proposals/00000000-0000-0000-0000-000000000001/archive").header("X-Analyst", "admin-a").contentType("application/json").content("{\"reason\":\"synthetic duplicate\"}")).andExpect(status().isOk()); verify(proposals).archive(any(), eq("admin-a"), eq("synthetic duplicate")); }
    @Test void preserves_safe_correlation_id() throws Exception { api.perform(post("/proposals/" + PROPOSAL_ID + "/bureau").header("X-Analyst", "analyst-1").header("X-Correlation-Id", "synthetic-operation-1").contentType("application/json").content("{\"cpf\":\"" + COMPLETE_CPF + "\"}")).andExpect(status().isAccepted()).andExpect(org.springframework.test.web.servlet.result.MockMvcResultMatchers.header().string("X-Correlation-Id", "synthetic-operation-1")); }
}
