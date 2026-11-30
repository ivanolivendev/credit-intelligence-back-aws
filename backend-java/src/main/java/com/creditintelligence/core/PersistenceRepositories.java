package com.creditintelligence.core;

import java.util.List;
import java.util.UUID;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;

interface ProposalRepository extends JpaRepository<ProposalEntity, UUID> {
    Page<ProposalEntity> findByOwnerIdAndArchivedAtIsNullOrderByCreatedAtDesc(String ownerId, Pageable pageable);
    Page<ProposalEntity> findByArchivedAtIsNullOrderByCreatedAtDesc(Pageable pageable);
}
interface OutboxRepository extends JpaRepository<OutboxEventEntity, UUID> { List<OutboxEventEntity> findByPublishedAtIsNull(); }
interface ProcessedResultRepository extends JpaRepository<ProcessedResultEntity, String> { }
