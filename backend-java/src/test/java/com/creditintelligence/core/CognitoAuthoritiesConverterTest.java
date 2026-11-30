package com.creditintelligence.core;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Instant;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.springframework.security.oauth2.jwt.Jwt;

class CognitoAuthoritiesConverterTest {
    @Test
    void maps_cognito_groups_to_application_roles() {
        Jwt token = new Jwt("token", Instant.now(), Instant.now().plusSeconds(60),
                java.util.Map.of("alg", "none"),
                java.util.Map.of("sub", "analyst-1", "cognito:groups", List.of("analyst", "admin")));

        assertThat(new CognitoAuthoritiesConverter().convert(token))
                .extracting(Object::toString)
                .containsExactlyInAnyOrder("ROLE_ANALYST", "ROLE_ADMIN");
    }
}
