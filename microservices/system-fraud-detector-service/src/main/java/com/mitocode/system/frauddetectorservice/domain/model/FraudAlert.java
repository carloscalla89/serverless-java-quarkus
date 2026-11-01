package com.mitocode.system.frauddetectorservice.domain.model;

import java.math.BigDecimal;
import java.time.OffsetDateTime;
import java.util.UUID;

public record FraudAlert(
        UUID id,
        UUID eventId,
        UUID transactionId,
        String accountId,
        String customerId,
        String ruleCode,
        String ruleName,
        Severity severity,
        BigDecimal amount,
        String currency,
        String transactionType,
        String originCountry,
        String destinationCountry,
        String description,
        AlertStatus status,
        OffsetDateTime eventOccurredAt,
        OffsetDateTime detectedAt,
        String traceId,
        OffsetDateTime createdAt,
        OffsetDateTime updatedAt) {
}
