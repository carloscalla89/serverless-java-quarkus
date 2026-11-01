package com.mitocode.system.frauddetectorservice.domain.dto;

import java.math.BigDecimal;
import java.time.OffsetDateTime;
import java.util.UUID;

import com.mitocode.system.frauddetectorservice.domain.model.FraudAlert;

import io.quarkus.runtime.annotations.RegisterForReflection;

@RegisterForReflection
public record FraudAlertDto(
        UUID id,
        UUID eventId,
        UUID transactionId,
        String accountId,
        String customerId,
        String ruleCode,
        String ruleName,
        String severity,
        BigDecimal amount,
        String currency,
        String transactionType,
        String originCountry,
        String destinationCountry,
        String description,
        String status,
        OffsetDateTime eventOccurredAt,
        OffsetDateTime detectedAt,
        String traceId,
        OffsetDateTime createdAt,
        OffsetDateTime updatedAt) {

    public static FraudAlertDto from(FraudAlert alert) {
        return new FraudAlertDto(
                alert.id(),
                alert.eventId(),
                alert.transactionId(),
                alert.accountId(),
                alert.customerId(),
                alert.ruleCode(),
                alert.ruleName(),
                alert.severity().name(),
                alert.amount(),
                alert.currency(),
                alert.transactionType(),
                alert.originCountry(),
                alert.destinationCountry(),
                alert.description(),
                alert.status().name(),
                alert.eventOccurredAt(),
                alert.detectedAt(),
                alert.traceId(),
                alert.createdAt(),
                alert.updatedAt());
    }
}
