package com.creditintelligence.core;

import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

@Entity @Table(name = "processed_results")
class ProcessedResultEntity {
    @Id String operationId;
    protected ProcessedResultEntity() { }
    ProcessedResultEntity(String operationId) { this.operationId = operationId; }
}
