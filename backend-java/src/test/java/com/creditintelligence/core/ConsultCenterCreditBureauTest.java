package com.creditintelligence.core;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.test.web.client.match.MockRestRequestMatchers.header;
import static org.springframework.test.web.client.match.MockRestRequestMatchers.requestTo;
import static org.springframework.test.web.client.response.MockRestResponseCreators.withServerError;
import static org.springframework.test.web.client.response.MockRestResponseCreators.withSuccess;

import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;
import org.springframework.http.HttpStatus;
import org.springframework.test.web.client.MockRestServiceServer;
import org.springframework.web.client.RestClient;

class ConsultCenterCreditBureauTest {
    @Test
    void rejects_consultation_when_api_token_is_missing() {
        org.springframework.web.client.RestClient client = org.mockito.Mockito.mock(org.springframework.web.client.RestClient.class);
        ConsultCenterCreditBureau bureau = new ConsultCenterCreditBureau(client, "", "11144477735");

        assertThatThrownBy(() -> bureau.consult("synthetic-proposal"))
                .isInstanceOf(BureauUnavailableException.class);
        org.mockito.Mockito.verifyNoInteractions(client);
    }

    private static final String ENDPOINT = "https://api.consultcenter.com.br/v3/consultas/credit-bureau?cpf=11144477735";
    private static final String RESPONSE = """
            {"consulta":{"produto":"credit_bureau","produto_id":4042},"dados":{},"avisos":[]}
            """;

    @Test
    void calls_v3_sandbox_with_synthetic_fixture_and_maps_safe_reference() {
        RestClient.Builder builder = RestClient.builder().baseUrl("https://api.consultcenter.com.br");
        MockRestServiceServer server = MockRestServiceServer.bindTo(builder).build();
        server.expect(requestTo(ENDPOINT))
                .andExpect(header("APITOKEN", "sandbox-test-token"))
                .andRespond(withSuccess(RESPONSE, MediaType.APPLICATION_JSON));
        CreditBureauPort bureau = new ConsultCenterCreditBureau(builder.build(),
                "sandbox-test-token", "11144477735");

        BureauResult result = bureau.consult("proposal-1");

        assertThat(result.status()).isEqualTo("AVAILABLE");
        assertThat(result.reference()).isEqualTo("consult-center-4042");
        server.verify();
    }

    @Test
    void maps_upstream_failure_to_bureau_unavailable() {
        RestClient.Builder builder = RestClient.builder().baseUrl("https://api.consultcenter.com.br");
        MockRestServiceServer server = MockRestServiceServer.bindTo(builder).build();
        server.expect(requestTo(ENDPOINT)).andRespond(withServerError());
        CreditBureauPort bureau = new ConsultCenterCreditBureau(builder.build(),
                "sandbox-test-token", "11144477735");

        assertThatThrownBy(() -> bureau.consult("proposal-1"))
                .isInstanceOf(BureauUnavailableException.class);
        server.verify();
    }

    @Test
    void maps_documented_sandbox_provider_unavailable_502_to_bureau_unavailable() {
        RestClient.Builder builder = RestClient.builder().baseUrl("https://api.consultcenter.com.br");
        MockRestServiceServer server = MockRestServiceServer.bindTo(builder).build();
        server.expect(requestTo(ENDPOINT)).andRespond(org.springframework.test.web.client.response.MockRestResponseCreators.withStatus(HttpStatus.BAD_GATEWAY)
                .contentType(MediaType.APPLICATION_JSON)
                .body("""
                        {"erro":{"codigo":"fornecedor_indisponivel"}}
                        """));
        CreditBureauPort bureau = new ConsultCenterCreditBureau(builder.build(),
                "sandbox-test-token", "11144477735");

        assertThatThrownBy(() -> bureau.consult("proposal-1"))
                .isInstanceOf(BureauUnavailableException.class);
        server.verify();
    }
}
