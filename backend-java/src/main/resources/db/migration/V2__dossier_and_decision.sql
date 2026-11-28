ALTER TABLE proposals ADD COLUMN dossier JSONB;
ALTER TABLE proposals ADD COLUMN decision VARCHAR(16);
ALTER TABLE proposals ADD COLUMN decision_by VARCHAR(128);
