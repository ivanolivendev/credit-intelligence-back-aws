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
    private final CreditBureauPort bureau = proposalId -> {
        if (proposalId.startsWith("unavailable-")) throw new BureauUnavailableException();
        return new BureauResult("AVAILABLE", "consult-center-4042");
    };
    private final MockMvc api = MockMvcBuilders.standaloneSetup(new ProposalController(proposals, bureau)).setControllerAdvice(new ApiErrors()).addFilters(new CorrelationIdFilter()).build();
    @Test void accepts_sandbox_bureau_request() throws Exception { api.perform(post("/proposals/proposal-1/bureau")).andExpect(status().isAccepted()); }
    @Test void maps_bureau_unavailability_to_503() throws Exception { api.perform(post("/proposals/unavailable-1/bureau")).andExpect(status().isServiceUnavailable()); }
    @Test void exposes_analysis_without_automatic_decision() throws Exception { when(proposals.analyze(any(), anyString(), any())).thenReturn(new FinancialAnalysis(new java.math.BigDecimal("3000.00"), new java.math.BigDecimal("2000.00"), new java.math.BigDecimal("0.3600"), null)); api.perform(post("/proposals/00000000-0000-0000-0000-000000000001/analyze").header("X-Analyst", "a").contentType("application/json").content("{\"monthlyIncome\":5000,\"monthlyExpenses\":1200,\"monthlyObligations\":800,\"requestedInstallment\":1000}")).andExpect(status().isOk()).andExpect(jsonPath("$.decision").value(org.hamcrest.Matchers.nullValue())); }
    @Test void delegates_human_decision() throws Exception { api.perform(post("/proposals/00000000-0000-0000-0000-000000000001/decision").header("X-Analyst", "a").contentType("application/json").content("{\"decision\":\"APPROVED\"}")).andExpect(status().isOk()); verify(proposals).decide(any(), eq("a"), eq("APPROVED")); }
    @Test void delegates_administrative_archive_with_reason() throws Exception { api.perform(post("/proposals/00000000-0000-0000-0000-000000000001/archive").header("X-Analyst", "admin-a").contentType("application/json").content("{\"reason\":\"synthetic duplicate\"}")).andExpect(status().isOk()); verify(proposals).archive(any(), eq("admin-a"), eq("synthetic duplicate")); }
    @Test void preserves_safe_correlation_id() throws Exception { api.perform(post("/proposals/proposal-1/bureau").header("X-Correlation-Id", "synthetic-operation-1")).andExpect(status().isAccepted()).andExpect(org.springframework.test.web.servlet.result.MockMvcResultMatchers.header().string("X-Correlation-Id", "synthetic-operation-1")); }
}
