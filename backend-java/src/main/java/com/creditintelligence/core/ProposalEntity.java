package com.creditintelligence.core;

import java.util.UUID;
import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

@Entity @Table(name = "proposals")
class ProposalEntity {
    @Id UUID id;
    @Column(name = "owner_id", nullable = false) String ownerId;
    @Column(name = "document_key", nullable = false) String documentKey;
    @Column(nullable = false) String status;
    @Column(name = "extraction_status") String extractionStatus;
    @Column(name = "extraction_error_code") String extractionErrorCode;
    @JdbcTypeCode(SqlTypes.JSON) @Column(name = "extracted_data", columnDefinition = "jsonb") String extractedData;
    @Column(name = "created_at", insertable = false, updatable = false) java.time.Instant createdAt;
    @JdbcTypeCode(SqlTypes.JSON) @Column(columnDefinition = "jsonb") String dossier;
    @Column(name = "bureau_status") String bureauStatus;
    @Column(name = "bureau_reference") String bureauReference;
    String decision;
    @Column(name = "decision_by") String decisionBy;
    @Column(name = "archived_at") java.time.Instant archivedAt;
    @Column(name = "archived_by") String archivedBy;
    @Column(name = "archive_reason") String archiveReason;
    protected ProposalEntity() { }
    ProposalEntity(String ownerId, String documentKey) { this(UUID.randomUUID(), ownerId, documentKey); }
    ProposalEntity(UUID id, String ownerId, String documentKey) { this.id = id; this.ownerId = ownerId; this.documentKey = documentKey; this.status = "DRAFT"; this.extractionStatus = "NOT_STARTED"; }
}
