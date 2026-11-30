package com.creditintelligence.core;

import static io.restassured.RestAssured.given;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.jwt;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import io.restassured.RestAssured;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.test.web.servlet.MockMvc;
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
@AutoConfigureMockMvc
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
    @Autowired MockMvc mockMvc;
    @BeforeEach void baseUrl() { RestAssured.port = port; }

    @Test
    void rejects_a_proposal_request_without_a_jwt() {
        given().contentType("application/json").body("{\"documentKey\":\"proposals/synthetic.pdf\"}")
                .when().post("/proposals")
                .then().statusCode(401);
    }

    @Test
    void denies_prometheus_metrics_to_non_loopback_clients() throws Exception {
        mockMvc.perform(get("/actuator/prometheus").with(jwt()).with(request -> {
            request.setRemoteAddr("10.42.1.25");
            return request;
        })).andExpect(status().isForbidden());
    }
}
