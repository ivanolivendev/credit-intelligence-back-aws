package com.creditintelligence.core;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.springframework.test.web.client.match.MockRestRequestMatchers.header;
import static org.springframework.test.web.client.match.MockRestRequestMatchers.requestTo;
import static org.springframework.test.web.client.response.MockRestResponseCreators.withSuccess;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.HttpStatus;
import org.springframework.test.web.client.MockRestServiceServer;
import org.springframework.web.client.RestClient;

class ConsultCenterCreditBureauTest {
    @Test
    void rejects_consultation_when_api_token_is_missing() {
        org.springframework.web.client.RestClient client = org.mockito.Mockito.mock(org.springframework.web.client.RestClient.class);
        ConsultCenterCreditBureau bureau = new ConsultCenterCreditBureau(client, "");

        assertThatThrownBy(() -> bureau.consult("11144477735"))
                .isInstanceOf(BureauUnavailableException.class);
        org.mockito.Mockito.verifyNoInteractions(client);
    }

    private static String endpoint(String cpf) {
        return "https://api.consultcenter.com.br/v3/consultas/credit-bureau?cpf=" + cpf;
    }
    private static final String RESPONSE = """
            {"consulta":{"produto":"credit_bureau","produto_id":4042},"dados":{},"avisos":[]}
            """;

    @Test
    void forwards_the_selected_complete_and_clean_sandbox_cpfs() {
        RestClient.Builder builder = RestClient.builder().baseUrl("https://api.consultcenter.com.br");
        MockRestServiceServer server = MockRestServiceServer.bindTo(builder).build();
        server.expect(requestTo(endpoint("11144477735")))
                .andExpect(header("APITOKEN", "sandbox-test-token"))
                .andRespond(withSuccess(RESPONSE, MediaType.APPLICATION_JSON));
        server.expect(requestTo(endpoint("52998224725")))
                .andExpect(header("APITOKEN", "sandbox-test-token"))
                .andRespond(withSuccess(RESPONSE, MediaType.APPLICATION_JSON));
        CreditBureauPort bureau = new ConsultCenterCreditBureau(builder.build(), "sandbox-test-token");

        BureauResult complete = bureau.consult("11144477735");
        BureauResult clean = bureau.consult("52998224725");

        assertThat(complete.status()).isEqualTo("AVAILABLE");
        assertThat(complete.reference()).isEqualTo("consult-center-4042");
        assertThat(clean.status()).isEqualTo("AVAILABLE");
        assertThat(clean.reference()).isEqualTo("consult-center-4042");
        server.verify();
    }

    @Test
    void maps_the_documented_unavailable_sandbox_cpf_to_bureau_unavailable() {
        RestClient.Builder builder = RestClient.builder().baseUrl("https://api.consultcenter.com.br");
        MockRestServiceServer server = MockRestServiceServer.bindTo(builder).build();
        server.expect(requestTo(endpoint("50250250284")))
                .andRespond(org.springframework.test.web.client.response.MockRestResponseCreators
                        .withStatus(HttpStatus.BAD_GATEWAY)
                        .contentType(MediaType.APPLICATION_JSON)
                        .body("""
                                {"erro":{"codigo":"fornecedor_indisponivel"}}
                                """));
        CreditBureauPort bureau = new ConsultCenterCreditBureau(builder.build(), "sandbox-test-token");

        assertThatThrownBy(() -> bureau.consult("50250250284"))
                .isInstanceOf(BureauUnavailableException.class);
        server.verify();
    }
}
