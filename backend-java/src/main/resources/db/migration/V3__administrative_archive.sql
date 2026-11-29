ALTER TABLE proposals ADD COLUMN archived_at TIMESTAMPTZ;
ALTER TABLE proposals ADD COLUMN archived_by VARCHAR(128);
ALTER TABLE proposals ADD COLUMN archive_reason VARCHAR(512);
