CREATE TABLE IF NOT EXISTS kode_pembayaran (
  id int unsigned NOT NULL AUTO_INCREMENT,
  tagihan_id int unsigned NOT NULL,
  metode enum('transfer_bank','ewallet') COLLATE utf8mb4_unicode_ci NOT NULL,
  kode char(12) COLLATE utf8mb4_unicode_ci NOT NULL,
  jumlah int unsigned NOT NULL,
  kedaluwarsa_at datetime(3) NOT NULL,
  status enum('aktif','terpakai','kedaluwarsa','dibatalkan') COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'aktif',
  created_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_kode_pembayaran_kode (kode),
  KEY idx_kode_pembayaran_tagihan_status (tagihan_id,status),
  CONSTRAINT fk_kode_pembayaran_tagihan FOREIGN KEY (tagihan_id) REFERENCES tagihan (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
