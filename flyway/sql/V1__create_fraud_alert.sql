-- V1: tabla de alertas de fraude
-- La unicidad (event_id, rule_code) implementa la idempotencia ante reentregas de Kafka:
-- un mismo evento puede generar varias alertas (una por regla), pero nunca duplicadas.

CREATE TABLE fraud_alert (
    id                  UUID PRIMARY KEY,
    event_id            UUID NOT NULL,
    transaction_id      UUID NOT NULL,
    account_id          VARCHAR(64)  NOT NULL,
    customer_id         VARCHAR(64),
    rule_code           VARCHAR(64)  NOT NULL,
    rule_name           VARCHAR(128) NOT NULL,
    severity            VARCHAR(16)  NOT NULL,
    amount              NUMERIC(19,2) NOT NULL,
    currency            VARCHAR(3)   NOT NULL,
    transaction_type    VARCHAR(32)  NOT NULL,
    origin_country      VARCHAR(2),
    destination_country VARCHAR(2),
    description         VARCHAR(512) NOT NULL,
    status              VARCHAR(16)  NOT NULL DEFAULT 'OPEN',
    event_occurred_at   TIMESTAMPTZ  NOT NULL,
    detected_at         TIMESTAMPTZ  NOT NULL,
    trace_id            VARCHAR(32),
    created_at          TIMESTAMPTZ  NOT NULL DEFAULT now(),
    updated_at          TIMESTAMPTZ,

    CONSTRAINT uq_fraud_alert_event_rule UNIQUE (event_id, rule_code)
);

CREATE INDEX idx_fraud_alert_account  ON fraud_alert (account_id);
CREATE INDEX idx_fraud_alert_status   ON fraud_alert (status);
CREATE INDEX idx_fraud_alert_detected ON fraud_alert (detected_at DESC);
