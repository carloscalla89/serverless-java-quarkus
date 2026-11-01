package com.mitocode.system.frauddetectorservice.domain.model;

import java.math.BigDecimal;
import java.time.OffsetDateTime;
import java.util.UUID;

public record TransactionEvent(
        UUID eventId,
        String eventType,
        OffsetDateTime occurredAt,
        UUID transactionId,
        String accountId,
        String customerId,
        TransactionType transactionType,
        BigDecimal amount,
        String currency,
        String originCountry,
        String destinationCountry,
        String channel,
        String description) {
}
