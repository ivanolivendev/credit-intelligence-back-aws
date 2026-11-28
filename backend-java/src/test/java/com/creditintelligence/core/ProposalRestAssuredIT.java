package com.creditintelligence.core;

import static io.restassured.RestAssured.given;
import static org.hamcrest.Matchers.equalTo;
import io.restassured.RestAssured;
import org.junit.jupiter.api.*;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.testcontainers.containers.PostgreSQLContainer;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class ProposalRestAssuredIT {
    static final PostgreSQLContainer<?> POSTGRES = new PostgreSQLContainer<>("postgres:16-alpine");
    static { POSTGRES.start(); }
    @AfterAll static void stop() { POSTGRES.stop(); }
    @DynamicPropertySource static void database(DynamicPropertyRegistry registry) { registry.add("spring.datasource.url", POSTGRES::getJdbcUrl); registry.add("spring.datasource.username", POSTGRES::getUsername); registry.add("spring.datasource.password", POSTGRES::getPassword); }
    @LocalServerPort int port;
    @BeforeEach void baseUrl() { RestAssured.port = port; }
    @Test void creates_proposal_on_running_server() { given().header("X-Analyst", "rest-assured-analyst").contentType("application/json").body("{\"documentKey\":\"proposals/rest.pdf\"}").when().post("/proposals").then().statusCode(201).body("status", equalTo("DRAFT")); }
}
