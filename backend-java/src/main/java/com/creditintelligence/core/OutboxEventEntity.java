package com.creditintelligence.core;

import java.util.UUID;
import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

@Entity @Table(name = "outbox_events")
class OutboxEventEntity {
    @Id UUID id = UUID.randomUUID();
    @Column(name = "proposal_id", nullable = false) UUID proposalId;
    @Column(name = "operation_id", nullable = false, unique = true) String operationId;
    @Column(name = "event_type", nullable = false) String eventType;
    @JdbcTypeCode(SqlTypes.JSON) @Column(nullable = false, columnDefinition = "jsonb") String payload;
    @Column(name = "published_at") java.time.Instant publishedAt;
    protected OutboxEventEntity() { }
    OutboxEventEntity(UUID proposalId, String operationId, String eventType, String payload) {
        this.proposalId = proposalId;
        this.operationId = operationId;
        this.eventType = eventType;
        this.payload = payload;
    }
}
