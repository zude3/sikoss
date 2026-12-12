CREATE TABLE IF NOT EXISTS perpanjangan_tagihan (
  id int unsigned NOT NULL AUTO_INCREMENT,
  tagihan_id int unsigned NOT NULL,
  jatuh_tempo_lama date NOT NULL,
  jatuh_tempo_diminta date NOT NULL,
  alasan varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL,
  status enum('menunggu','disetujui','ditolak','dibatalkan') COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'menunggu',
  catatan_keputusan varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  process_after datetime(3) DEFAULT NULL,
  created_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_perpanjangan_tagihan_status (tagihan_id,status),
  CONSTRAINT fk_perpanjangan_tagihan FOREIGN KEY (tagihan_id) REFERENCES tagihan (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
