ALTER TABLE riwayat_pencarian ADD COLUMN criteria JSON NULL;

ALTER TABLE riwayat_pencarian ADD COLUMN criteria_hash CHAR(64) NULL;

ALTER TABLE riwayat_pencarian ADD COLUMN searched_at DATETIME(3) NULL;
