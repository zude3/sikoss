CREATE TABLE IF NOT EXISTS tagihan (
  id int unsigned NOT NULL AUTO_INCREMENT,
  booking_id int unsigned NOT NULL,
  periode date NOT NULL,
  jumlah int unsigned NOT NULL,
  jatuh_tempo date NOT NULL,
  status enum('belum_bayar','menunggu_verifikasi','lunas','ditolak','terlambat') COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'belum_bayar',
  tgl_lunas date DEFAULT NULL,
  created_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_tagihan_periode (booking_id,periode),
  KEY idx_tagihan_status (status,jatuh_tempo),
  CONSTRAINT fk_tagihan_booking FOREIGN KEY (booking_id) REFERENCES booking (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS bukti_pembayaran (
  id int unsigned NOT NULL AUTO_INCREMENT,
  tagihan_id int unsigned NOT NULL,
  path varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL,
  catatan_penolakan varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  created_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_bukti_tagihan (tagihan_id),
  CONSTRAINT fk_bukti_tagihan FOREIGN KEY (tagihan_id) REFERENCES tagihan (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE kos ADD COLUMN bank VARCHAR(60) NULL;

ALTER TABLE kos ADD COLUMN nomor_rekening VARCHAR(40) NULL;

ALTER TABLE tagihan ADD COLUMN periode_selesai DATE NULL;

ALTER TABLE bukti_pembayaran ADD COLUMN mime VARCHAR(30) NULL;

ALTER TABLE bukti_pembayaran ADD COLUMN photo MEDIUMBLOB NULL;

ALTER TABLE bukti_pembayaran ADD COLUMN attempt SMALLINT UNSIGNED NOT NULL DEFAULT 1;

ALTER TABLE bukti_pembayaran ADD COLUMN process_after DATETIME(3) NULL;
