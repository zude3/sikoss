CREATE TABLE IF NOT EXISTS ulasan (
  id int unsigned NOT NULL AUTO_INCREMENT,
  user_id int unsigned NOT NULL,
  booking_id int unsigned NOT NULL,
  kos_id int unsigned NOT NULL,
  rating tinyint unsigned NOT NULL,
  komentar varchar(1000) COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  created_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_ulasan_booking (booking_id),
  KEY idx_ulasan_kos (kos_id,rating),
  KEY idx_ulasan_user (user_id),
  CONSTRAINT fk_ulasan_booking FOREIGN KEY (booking_id) REFERENCES booking (id) ON DELETE CASCADE,
  CONSTRAINT fk_ulasan_kos FOREIGN KEY (kos_id) REFERENCES kos (id) ON DELETE CASCADE,
  CONSTRAINT fk_ulasan_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE,
  CONSTRAINT chk_ulasan_rating CHECK ((`rating` between 1 and 5))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS ulasan_foto (
  id int unsigned NOT NULL AUTO_INCREMENT,
  ulasan_id int unsigned NOT NULL,
  path varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL,
  PRIMARY KEY (id),
  KEY idx_ulasan_foto (ulasan_id),
  CONSTRAINT fk_ulasan_foto FOREIGN KEY (ulasan_id) REFERENCES ulasan (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE ulasan_foto ADD COLUMN mime VARCHAR(30) NULL;

ALTER TABLE ulasan_foto ADD COLUMN photo MEDIUMBLOB NULL;
