-- Sistema de gestion operativa S&C
-- MySQL 5.7+ / 8.0  ·  InnoDB  ·  utf8mb4
--
-- Cubre el flujo central del pedido y su auditoria de transiciones.
-- Se omiten columnas secundarias para mantener el esquema legible.

SET NAMES utf8mb4;

CREATE TABLE clients (
  id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  name        VARCHAR(255) NOT NULL,
  created_at  DATETIME NOT NULL,
  updated_at  DATETIME NOT NULL,
  PRIMARY KEY (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE users (
  id          BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  name        VARCHAR(255) NOT NULL,
  email       VARCHAR(255) NOT NULL,
  role        VARCHAR(32)  NOT NULL,   -- ventas, operaciones, headhunter, atc, contabilidad
  area        VARCHAR(32)  NOT NULL,   -- comercial, operacion, seleccion, administracion
  active      TINYINT(1)   NOT NULL DEFAULT 1,
  created_at  DATETIME NOT NULL,
  updated_at  DATETIME NOT NULL,
  PRIMARY KEY (id),
  UNIQUE KEY idx_users_email (email),
  KEY idx_users_role (role)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE orders (
  id                     BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  client_id              BIGINT UNSIGNED NOT NULL,
  state                  VARCHAR(32) NOT NULL DEFAULT 'nuevo',
  -- Valores validos (validados en la aplicacion):
  -- nuevo, cita_confirmada, dupla_formada, seleccionada, colocado
  assigned_candidate_id  BIGINT UNSIGNED NULL,
  appointment_at         DATETIME NULL,
  anticipo_cents         INT UNSIGNED NULL,
  created_by_user_id     BIGINT UNSIGNED NOT NULL,
  created_at             DATETIME NOT NULL,
  updated_at             DATETIME NOT NULL,
  PRIMARY KEY (id),
  KEY idx_orders_state (state),
  KEY idx_orders_state_updated (state, updated_at),
  KEY idx_orders_client (client_id),
  CONSTRAINT fk_orders_client  FOREIGN KEY (client_id)          REFERENCES clients (id),
  CONSTRAINT fk_orders_creator FOREIGN KEY (created_by_user_id) REFERENCES users (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE order_state_transitions (
  id                    BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  order_id              BIGINT UNSIGNED NOT NULL,
  from_state            VARCHAR(32) NOT NULL,
  to_state              VARCHAR(32) NOT NULL,
  performed_by_user_id  BIGINT UNSIGNED NOT NULL,
  performed_by_area     VARCHAR(32) NOT NULL,
  reason                VARCHAR(500) NULL,
  -- DATETIME(3): precision de milisegundos para ordenar transiciones
  -- que pueden ocurrir en la misma fraccion de segundo.
  occurred_at           DATETIME(3) NOT NULL,
  PRIMARY KEY (id),
  KEY idx_ost_order_time   (order_id, occurred_at),
  KEY idx_ost_user         (performed_by_user_id),
  KEY idx_ost_target_time  (to_state, occurred_at),
  CONSTRAINT fk_ost_order FOREIGN KEY (order_id)             REFERENCES orders (id),
  CONSTRAINT fk_ost_user  FOREIGN KEY (performed_by_user_id) REFERENCES users  (id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;
