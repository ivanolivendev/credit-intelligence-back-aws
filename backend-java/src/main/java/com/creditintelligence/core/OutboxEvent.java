package com.creditintelligence.core;

public record OutboxEvent(String proposalId, String operationId, String type, String documentKey) { }
