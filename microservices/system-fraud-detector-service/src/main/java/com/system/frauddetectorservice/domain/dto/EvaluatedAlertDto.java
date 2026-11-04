package com.system.frauddetectorservice.domain.dto;

import java.time.OffsetDateTime;
import java.util.UUID;

import com.system.frauddetectorservice.domain.model.FraudAlert;

import io.quarkus.runtime.annotations.RegisterForReflection;

// Vista delgada de la alerta para el POST /transactions/evaluate: expone solo los
// campos necesarios para el consumidor de la ingesta, sin el detalle completo de
// consulta (cuenta, montos, países, etc.) que sigue viviendo en FraudAlertDto.
@RegisterForReflection
public record EvaluatedAlertDto(
        UUID id,
        UUID eventId,
        UUID transactionId,
        String ruleCode,
        String ruleName,
        String severity,
        String transactionType,
        String description,
        String status,
        OffsetDateTime eventOccurredAt,
        OffsetDateTime detectedAt,
        String traceId,
        OffsetDateTime createdAt) {

    public static EvaluatedAlertDto from(FraudAlert alert) {
        return new EvaluatedAlertDto(
                alert.id(),
                alert.eventId(),
                alert.transactionId(),
                alert.ruleCode(),
                alert.ruleName(),
                alert.severity().name(),
                alert.transactionType(),
                alert.description(),
                alert.status().name(),
                alert.eventOccurredAt(),
                alert.detectedAt(),
                alert.traceId(),
                alert.createdAt());
    }
}
