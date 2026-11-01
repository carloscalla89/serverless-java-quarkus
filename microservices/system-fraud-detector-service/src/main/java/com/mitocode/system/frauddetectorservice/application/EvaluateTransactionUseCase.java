package com.mitocode.system.frauddetectorservice.application;

import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;

import com.mitocode.system.frauddetectorservice.domain.model.AlertStatus;
import com.mitocode.system.frauddetectorservice.domain.model.FraudAlert;
import com.mitocode.system.frauddetectorservice.domain.model.FraudRuleMatch;
import com.mitocode.system.frauddetectorservice.domain.model.TransactionEvent;
import com.mitocode.system.frauddetectorservice.domain.service.FraudAlertRepository;
import com.mitocode.system.frauddetectorservice.domain.service.FraudRuleEngine;

import io.micrometer.core.instrument.MeterRegistry;
import jakarta.enterprise.context.ApplicationScoped;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;

// Orquesta la evaluación: reglas -> alertas -> persistencia idempotente.
// No lleva @Transactional: el límite transaccional vive en el adaptador de persistencia.
@Slf4j
@ApplicationScoped
@RequiredArgsConstructor
public class EvaluateTransactionUseCase {

    private final FraudAlertRepository repository;
    private final FraudRuleEngine ruleEngine;
    private final MeterRegistry meterRegistry;

    public List<FraudAlert> evaluate(TransactionEvent event, String traceId) {
        List<FraudRuleMatch> matches = ruleEngine.evaluate(event);
        if (matches.isEmpty()) {
            log.debug("Evento {} sin reglas disparadas", event.eventId());
            return List.of();
        }

        OffsetDateTime now = OffsetDateTime.now(ZoneOffset.UTC);
        List<FraudAlert> created = new ArrayList<>(matches.size());
        for (FraudRuleMatch match : matches) {
            FraudAlert alert = new FraudAlert(
                    UUID.randomUUID(),
                    event.eventId(),
                    event.transactionId(),
                    event.accountId(),
                    event.customerId(),
                    match.ruleCode(),
                    match.ruleName(),
                    match.severity(),
                    event.amount(),
                    event.currency(),
                    event.transactionType().name(),
                    event.originCountry(),
                    event.destinationCountry(),
                    match.description(),
                    AlertStatus.OPEN,
                    event.occurredAt(),
                    now,
                    traceId,
                    now,
                    null);
            if (repository.saveIfAbsent(alert)) {
                created.add(alert);
                meterRegistry.counter("fraud_alerts_created_total", "rule", match.ruleCode()).increment();
            } else {
                // La reentrega de Kafka no debe duplicar alertas
                log.debug("Alerta duplicada ignorada: evento {}, regla {}", event.eventId(), match.ruleCode());
            }
        }
        return created;
    }
}
