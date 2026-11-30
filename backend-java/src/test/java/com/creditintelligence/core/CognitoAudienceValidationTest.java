package com.creditintelligence.core;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Instant;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.springframework.security.oauth2.jwt.Jwt;

class CognitoAudienceValidationTest {
    @Test
    void accepts_access_token_with_matching_client_id_and_missing_audience() {
        Jwt token = new Jwt("token", Instant.now(), Instant.now().plusSeconds(60),
                Map.of("alg", "none"), Map.of("client_id", "api-client", "token_use", "access"));

        assertThat(ApiSecurityConfiguration.hasAcceptedAccessToken(token, "api-client")).isTrue();
    }

    @Test
    void accepts_matching_audience_claim() {
        Jwt token = new Jwt("token", Instant.now(), Instant.now().plusSeconds(60),
                Map.of("alg", "none"), Map.of("aud", List.of("resource-api"), "client_id", "api-client", "token_use", "access"));

        assertThat(ApiSecurityConfiguration.hasAcceptedAccessToken(token, "resource-api")).isTrue();
    }

    @Test
    void rejects_id_token_with_matching_audience() {
        Jwt token = new Jwt("token", Instant.now(), Instant.now().plusSeconds(60),
                Map.of("alg", "none"), Map.of("aud", List.of("api-client"), "token_use", "id"));

        assertThat(ApiSecurityConfiguration.hasAcceptedAccessToken(token, "api-client")).isFalse();
    }

    @Test
    void rejects_token_with_neither_matching_audience_nor_client_id() {
        Jwt token = new Jwt("token", Instant.now(), Instant.now().plusSeconds(60),
                Map.of("alg", "none"), Map.of("client_id", "another-client"));

        assertThat(ApiSecurityConfiguration.hasAcceptedAccessToken(token, "api-client")).isFalse();
    }
}
