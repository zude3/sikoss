CREATE TABLE IF NOT EXISTS booking (
  id int unsigned NOT NULL AUTO_INCREMENT,
  user_id int unsigned NOT NULL,
  kamar_id int unsigned NOT NULL,
  tgl_mulai date NOT NULL,
  durasi_bulan tinyint unsigned NOT NULL DEFAULT '1',
  tgl_selesai date NOT NULL,
  status enum('menunggu','disetujui','ditolak','dibatalkan','selesai') COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'menunggu',
  alasan_penolakan varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  created_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_booking_user (user_id,status),
  KEY idx_booking_kamar (kamar_id,status),
  CONSTRAINT fk_booking_kamar FOREIGN KEY (kamar_id) REFERENCES kamar (id) ON DELETE RESTRICT,
  CONSTRAINT fk_booking_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE,
  CONSTRAINT chk_booking_tanggal CHECK ((`tgl_selesai` > `tgl_mulai`))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS booking_modul2 (
  booking_id int unsigned NOT NULL,
  user_id int unsigned NOT NULL,
  monthly_price int unsigned NOT NULL,
  version int unsigned NOT NULL DEFAULT '0',
  decision_due_at datetime(3) DEFAULT NULL,
  history json NOT NULL,
  request_key varchar(64) DEFAULT NULL,
  request_hash char(64) DEFAULT NULL,
  PRIMARY KEY (booking_id),
  UNIQUE KEY uq_booking_request (user_id,request_key),
  KEY idx_booking_decision (decision_due_at),
  CONSTRAINT fk_modul2_booking FOREIGN KEY (booking_id) REFERENCES booking (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
