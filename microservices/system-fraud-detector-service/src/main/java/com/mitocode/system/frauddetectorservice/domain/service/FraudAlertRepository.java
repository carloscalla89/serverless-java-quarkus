package com.mitocode.system.frauddetectorservice.domain.service;

import java.time.OffsetDateTime;
import java.util.Optional;
import java.util.UUID;

import com.mitocode.system.frauddetectorservice.domain.model.AlertStatus;
import com.mitocode.system.frauddetectorservice.domain.model.FraudAlert;
import com.mitocode.system.frauddetectorservice.domain.model.PageResult;

// Puerto de salida: lo implementa el adaptador de persistencia en infrastructure.
public interface FraudAlertRepository {

    // Inserta solo si no existe la combinación event_id + rule_code (idempotencia ante reentregas de Kafka)
    boolean saveIfAbsent(FraudAlert alert);

    Optional<FraudAlert> findById(UUID id);

    PageResult<FraudAlert> findAll(int page, int size, AlertStatus status, String accountId);

    Optional<FraudAlert> updateStatus(UUID id, AlertStatus status, OffsetDateTime updatedAt);

    long countByAccountIdAndDetectedAtAfter(String accountId, OffsetDateTime after);
}
