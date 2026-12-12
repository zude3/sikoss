CREATE TABLE IF NOT EXISTS kos (
  id int unsigned NOT NULL AUTO_INCREMENT,
  nama varchar(120) COLLATE utf8mb4_unicode_ci NOT NULL,
  alamat varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL,
  lat decimal(9,6) NOT NULL,
  lng decimal(9,6) NOT NULL,
  deskripsi text COLLATE utf8mb4_unicode_ci,
  nama_pemilik varchar(100) COLLATE utf8mb4_unicode_ci NOT NULL,
  kontak_pemilik varchar(20) COLLATE utf8mb4_unicode_ci NOT NULL,
  pemilik_user_id int unsigned DEFAULT NULL,
  aktif tinyint(1) NOT NULL DEFAULT '1',
  created_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_kos_nama (nama),
  KEY idx_kos_lokasi (lat,lng),
  KEY idx_kos_pemilik_user (pemilik_user_id),
  CONSTRAINT fk_kos_pemilik_user FOREIGN KEY (pemilik_user_id) REFERENCES users (id) ON DELETE SET NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS kamar (
  id int unsigned NOT NULL AUTO_INCREMENT,
  kos_id int unsigned NOT NULL,
  nomor varchar(10) COLLATE utf8mb4_unicode_ci NOT NULL,
  harga int unsigned NOT NULL,
  tersedia tinyint(1) NOT NULL DEFAULT '1',
  PRIMARY KEY (id),
  UNIQUE KEY uq_kamar_nomor (kos_id,nomor),
  KEY idx_kamar_harga (harga),
  CONSTRAINT fk_kamar_kos FOREIGN KEY (kos_id) REFERENCES kos (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS kos_foto (
  id int unsigned NOT NULL AUTO_INCREMENT,
  kos_id int unsigned NOT NULL,
  path varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL,
  urutan tinyint unsigned NOT NULL DEFAULT '1',
  PRIMARY KEY (id),
  KEY idx_kos_foto_kos (kos_id),
  CONSTRAINT fk_kos_foto_kos FOREIGN KEY (kos_id) REFERENCES kos (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS fasilitas (
  id int unsigned NOT NULL AUTO_INCREMENT,
  nama varchar(60) COLLATE utf8mb4_unicode_ci NOT NULL,
  PRIMARY KEY (id),
  UNIQUE KEY uq_fasilitas_nama (nama)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS kos_fasilitas (
  kos_id int unsigned NOT NULL,
  fasilitas_id int unsigned NOT NULL,
  PRIMARY KEY (kos_id,fasilitas_id),
  KEY fk_kf_fasilitas (fasilitas_id),
  CONSTRAINT fk_kf_fasilitas FOREIGN KEY (fasilitas_id) REFERENCES fasilitas (id) ON DELETE CASCADE,
  CONSTRAINT fk_kf_kos FOREIGN KEY (kos_id) REFERENCES kos (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS favorit (
  id int unsigned NOT NULL AUTO_INCREMENT,
  user_id int unsigned NOT NULL,
  kos_id int unsigned NOT NULL,
  created_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_favorit (user_id,kos_id),
  KEY fk_favorit_kos (kos_id),
  CONSTRAINT fk_favorit_kos FOREIGN KEY (kos_id) REFERENCES kos (id) ON DELETE CASCADE,
  CONSTRAINT fk_favorit_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS riwayat_pencarian (
  id int unsigned NOT NULL AUTO_INCREMENT,
  user_id int unsigned NOT NULL,
  kata_kunci varchar(120) COLLATE utf8mb4_unicode_ci NOT NULL,
  created_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  KEY idx_riwayat_user (user_id,created_at),
  CONSTRAINT fk_riwayat_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

ALTER TABLE favorit ADD COLUMN alerts BOOLEAN NOT NULL DEFAULT TRUE;

ALTER TABLE favorit ADD COLUMN was_available BOOLEAN NULL;
