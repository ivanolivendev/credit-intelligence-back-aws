package com.creditintelligence.core;

import java.util.UUID;
import jakarta.persistence.*;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

@Entity @Table(name = "proposals")
class ProposalEntity {
    @Id UUID id;
    @Column(name = "owner_id", nullable = false) String ownerId;
    @Column(name = "document_key", nullable = false) String documentKey;
    @Column(nullable = false) String status;
    @JdbcTypeCode(SqlTypes.JSON) @Column(columnDefinition = "jsonb") String dossier;
    String decision;
    @Column(name = "decision_by") String decisionBy;
    protected ProposalEntity() { }
    ProposalEntity(String ownerId, String documentKey) { this.id = UUID.randomUUID(); this.ownerId = ownerId; this.documentKey = documentKey; this.status = "DRAFT"; }
}
