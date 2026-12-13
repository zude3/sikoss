CREATE TABLE IF NOT EXISTS fcm_outbox (
  id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  notification_id INT UNSIGNED NOT NULL,
  status ENUM('pending','processing','sent','failed') NOT NULL DEFAULT 'pending',
  attempts TINYINT UNSIGNED NOT NULL DEFAULT 0,
  next_attempt_at DATETIME(3) NOT NULL,
  last_error_code VARCHAR(80),
  processing_started_at DATETIME(3),
  created_at DATETIME(3) NOT NULL,
  sent_at DATETIME(3),
  UNIQUE KEY uq_fcm_outbox_notification (notification_id),
  INDEX idx_fcm_outbox_ready (status,next_attempt_at,id),
  CONSTRAINT fk_fcm_outbox_notification FOREIGN KEY (notification_id) REFERENCES notifications(id) ON DELETE CASCADE
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
