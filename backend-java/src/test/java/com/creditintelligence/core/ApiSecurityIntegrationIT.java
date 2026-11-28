package com.creditintelligence.core;

import static io.restassured.RestAssured.given;

import io.restassured.RestAssured;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.testcontainers.containers.PostgreSQLContainer;

@SpringBootTest(
        webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties = {
            "app.security.enabled=true",
            "app.security.issuer=https://issuer.example.test",
            "app.security.audience=credit-core-test"
        })
class ApiSecurityIntegrationIT {
    static final PostgreSQLContainer<?> POSTGRES = new PostgreSQLContainer<>("postgres:16-alpine");
    static { POSTGRES.start(); }

    @AfterAll static void stop() { POSTGRES.stop(); }
    @DynamicPropertySource static void database(DynamicPropertyRegistry registry) {
        registry.add("spring.datasource.url", POSTGRES::getJdbcUrl);
        registry.add("spring.datasource.username", POSTGRES::getUsername);
        registry.add("spring.datasource.password", POSTGRES::getPassword);
    }

    @LocalServerPort int port;
    @BeforeEach void baseUrl() { RestAssured.port = port; }

    @Test
    void rejects_a_proposal_request_without_a_jwt() {
        given().contentType("application/json").body("{\"documentKey\":\"proposals/synthetic.pdf\"}")
                .when().post("/proposals")
                .then().statusCode(401);
    }
}
