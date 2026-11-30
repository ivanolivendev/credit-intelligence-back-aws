package com.creditintelligence.core;

import com.fasterxml.jackson.databind.JsonNode;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientException;

@Component
class ConsultCenterCreditBureau implements CreditBureauPort {
    private final RestClient client;
    private final String apiToken;

    @Autowired
    ConsultCenterCreditBureau(
            RestClient.Builder builder,
            @Value("${consult-center.base-url}") String baseUrl,
            @Value("${consult-center.api-token}") String apiToken) {
        this(builder.baseUrl(baseUrl).build(), apiToken);
    }

    ConsultCenterCreditBureau(RestClient client, String apiToken) {
        this.client = client;
        this.apiToken = apiToken;
    }

    @Override
    public BureauResult consult(String cpf) {
        if (cpf == null || cpf.isBlank()) throw new InvalidBureauRequestException();
        if (apiToken == null || apiToken.isBlank()) throw new BureauUnavailableException();
        try {
            JsonNode response = client.get()
                    .uri(uriBuilder -> uriBuilder.path("/v3/consultas/credit-bureau")
                            .queryParam("cpf", cpf)
                            .build())
                    .header("APITOKEN", apiToken)
                    .retrieve()
                    .body(JsonNode.class);
            JsonNode productId = response == null ? null : response.path("consulta").get("produto_id");
            if (productId == null || !productId.canConvertToInt()) {
                throw new BureauUnavailableException();
            }
            return new BureauResult("AVAILABLE", "consult-center-" + productId.asInt());
        } catch (org.springframework.web.client.HttpClientErrorException.BadRequest exception) {
            throw new InvalidBureauRequestException();
        } catch (RestClientException exception) {
            throw new BureauUnavailableException();
        }
    }
}
