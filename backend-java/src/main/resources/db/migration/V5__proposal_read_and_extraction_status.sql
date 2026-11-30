ALTER TABLE proposals
    ADD COLUMN extraction_status VARCHAR(24) NOT NULL DEFAULT 'NOT_STARTED',
    ADD COLUMN extraction_error_code VARCHAR(80);

UPDATE proposals SET extraction_status = CASE
    WHEN status = 'COMPLETED' THEN 'COMPLETED'
    WHEN status = 'PENDING' THEN 'PENDING'
    ELSE 'NOT_STARTED'
END;
