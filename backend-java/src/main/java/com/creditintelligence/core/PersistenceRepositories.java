package com.creditintelligence.core;

import java.util.*;
import org.springframework.data.jpa.repository.JpaRepository;

interface ProposalRepository extends JpaRepository<ProposalEntity, UUID> { }
interface OutboxRepository extends JpaRepository<OutboxEventEntity, UUID> { List<OutboxEventEntity> findByPublishedAtIsNull(); }
interface ProcessedResultRepository extends JpaRepository<ProcessedResultEntity, String> { }
