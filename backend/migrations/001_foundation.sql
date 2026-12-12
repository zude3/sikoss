CREATE TABLE IF NOT EXISTS users (
  id int unsigned NOT NULL AUTO_INCREMENT,
  nama varchar(100) COLLATE utf8mb4_unicode_ci NOT NULL,
  email varchar(150) COLLATE utf8mb4_unicode_ci NOT NULL,
  no_hp varchar(20) COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  password_hash varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL,
  role enum('penyewa','pemilik') COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'penyewa',
  foto_profil varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL,
  created_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  UNIQUE KEY uq_users_email (email)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS sessions (
  token_hash CHAR(64) PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  expires_at DATETIME(3) NOT NULL,
  INDEX sessions_expiry (expires_at),
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB;

CREATE TABLE IF NOT EXISTS notifications (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  user_id INT UNSIGNED NOT NULL,
  module VARCHAR(25) NOT NULL,
  entity_id INT UNSIGNED NOT NULL,
  title VARCHAR(100) NOT NULL,
  message VARCHAR(240) NOT NULL,
  event_key VARCHAR(100),
  read_at DATETIME(3),
  created_at DATETIME(3) NOT NULL,
  UNIQUE KEY notification_event (user_id, event_key),
  INDEX notification_inbox (user_id, id),
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
