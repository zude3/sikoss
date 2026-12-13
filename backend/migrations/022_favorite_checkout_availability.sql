ALTER TABLE favorit ADD COLUMN alerts tinyint(1) NOT NULL DEFAULT 1;
ALTER TABLE favorit ADD COLUMN was_available tinyint(1) DEFAULT NULL;
