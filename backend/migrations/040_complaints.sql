CREATE TABLE IF NOT EXISTS komplain (
  id int unsigned NOT NULL AUTO_INCREMENT,
  user_id int unsigned NOT NULL,
  booking_id int unsigned NOT NULL,
  kategori enum('listrik','air','furnitur','kebersihan','lainnya') COLLATE utf8mb4_unicode_ci NOT NULL,
  deskripsi text COLLATE utf8mb4_unicode_ci NOT NULL,
  status enum('diterima','diproses','selesai') COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'diterima',
  dikonfirmasi tinyint(1) NOT NULL DEFAULT '0',
  tgl_konfirmasi datetime DEFAULT NULL,
  rating_penanganan tinyint unsigned DEFAULT NULL,
  komentar_penanganan varchar(500) COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  created_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_komplain_user (user_id,status),
  KEY idx_komplain_booking (booking_id),
  CONSTRAINT fk_komplain_booking FOREIGN KEY (booking_id) REFERENCES booking (id) ON DELETE CASCADE,
  CONSTRAINT fk_komplain_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE,
  CONSTRAINT chk_komplain_rating CHECK (((`rating_penanganan` is null) or (`rating_penanganan` between 1 and 5)))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS komplain_foto (
  id int unsigned NOT NULL AUTO_INCREMENT,
  komplain_id int unsigned NOT NULL,
  path varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL,
  urutan tinyint unsigned NOT NULL DEFAULT '1',
  PRIMARY KEY (id),
  KEY idx_komplain_foto (komplain_id),
  CONSTRAINT fk_komplain_foto FOREIGN KEY (komplain_id) REFERENCES komplain (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS komplain_log (
  id int unsigned NOT NULL AUTO_INCREMENT,
  komplain_id int unsigned NOT NULL,
  status enum('diterima','diproses','selesai','dikonfirmasi') COLLATE utf8mb4_unicode_ci NOT NULL,
  catatan varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  created_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_komplain_log (komplain_id,created_at),
  CONSTRAINT fk_komplain_log FOREIGN KEY (komplain_id) REFERENCES komplain (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE komplain ADD COLUMN kategori_detail VARCHAR(80) NULL;

ALTER TABLE komplain ADD COLUMN process_after DATETIME(3) NULL;

ALTER TABLE komplain_foto ADD COLUMN mime VARCHAR(30) NULL;

ALTER TABLE komplain_foto ADD COLUMN photo MEDIUMBLOB NULL;
