-- In-game bug reports and per-round runtime aggregation for the OpenDream server.
-- Written by monkestation/code/modules/bug_reports/ when SQL is enabled and no GitHub ISSUE_KEY is configured.
-- Separate from tgstation_schema.sql on purpose: it does not touch Monkestation's schema_revision versioning.
-- Idempotent (CREATE TABLE IF NOT EXISTS); db/start_db.sh applies it on every start.
-- Table names are unprefixed, like tgstation_schema.sql. If you set FEEDBACK_TABLEPREFIX, prefix them here as well.

CREATE TABLE IF NOT EXISTS `bug_report` (
  `id` INT(11) UNSIGNED NOT NULL AUTO_INCREMENT,
  `datetime` DATETIME NOT NULL,
  `round_id` INT(11) UNSIGNED NULL,
  `ckey` VARCHAR(32) NOT NULL,
  `mob_type` VARCHAR(255) NULL,
  `job` VARCHAR(64) NULL,
  `x` SMALLINT(5) UNSIGNED NULL,
  `y` SMALLINT(5) UNSIGNED NULL,
  `z` SMALLINT(5) UNSIGNED NULL,
  `area` VARCHAR(255) NULL,
  `area_type` VARCHAR(255) NULL,
  `map_name` VARCHAR(64) NULL,
  `category` VARCHAR(32) NULL,
  `title` VARCHAR(255) NOT NULL,
  `description` TEXT NOT NULL,
  `server_revision` VARCHAR(64) NULL COMMENT 'Monkestation commit',
  `od_revision` VARCHAR(64) NULL COMMENT 'OpenDream commit (OPENDREAM_COMMIT from the release BUILD_INFO)',
  `od_build` VARCHAR(128) NULL COMMENT 'release BUILD_VERSION and engine version',
  `client_version` VARCHAR(64) NULL COMMENT 'BYOND version of the client; NULL on OpenDream (not exposed)',
  `recent_runtimes` MEDIUMTEXT NULL COMMENT 'up to 20 distinct runtimes of the round, most recent first',
  `status` ENUM('open','fixed','wontfix','duplicate') NOT NULL DEFAULT 'open',
  `dev_notes` TEXT NULL,
  `status_changed_by` VARCHAR(32) NULL,
  `status_changed_at` DATETIME NULL,
  PRIMARY KEY (`id`),
  KEY `idx_bug_report_status` (`status`, `id`),
  KEY `idx_bug_report_round` (`round_id`),
  KEY `idx_bug_report_ckey` (`ckey`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

-- One row per (round, source file, line). count is the round's running total, so rewriting a row is idempotent.
-- message is the first message seen in the round, last_message the latest one.
CREATE TABLE IF NOT EXISTS `runtime_report` (
  `id` INT(11) UNSIGNED NOT NULL AUTO_INCREMENT,
  `round_id` INT(11) UNSIGNED NOT NULL,
  `file` VARCHAR(255) NOT NULL,
  `line` INT(11) UNSIGNED NOT NULL,
  `message` TEXT NOT NULL,
  `last_message` TEXT NULL,
  `count` INT(11) UNSIGNED NOT NULL DEFAULT 1,
  `first_seen` DATETIME NOT NULL,
  `last_seen` DATETIME NOT NULL,
  `revision` VARCHAR(64) NULL COMMENT 'Monkestation commit',
  `od_revision` VARCHAR(64) NULL COMMENT 'OpenDream commit',
  PRIMARY KEY (`id`),
  UNIQUE KEY `idx_runtime_report_source` (`round_id`, `file`, `line`),
  KEY `idx_runtime_report_file_line` (`file`, `line`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
