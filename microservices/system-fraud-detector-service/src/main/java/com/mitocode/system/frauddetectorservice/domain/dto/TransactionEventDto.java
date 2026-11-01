package com.mitocode.system.frauddetectorservice.domain.dto;

import java.math.BigDecimal;
import java.time.OffsetDateTime;
import java.util.UUID;

import com.mitocode.system.frauddetectorservice.domain.model.TransactionEvent;
import com.mitocode.system.frauddetectorservice.domain.model.TransactionType;

import io.quarkus.runtime.annotations.RegisterForReflection;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.Size;

// Contrato del evento que llega por Kafka; la validación se ejecuta en el consumidor.
@RegisterForReflection
public record TransactionEventDto(
        @NotNull(message = "eventId es obligatorio") UUID eventId,
        String eventType,
        @NotNull(message = "occurredAt es obligatorio") OffsetDateTime occurredAt,
        @NotNull(message = "transactionId es obligatorio") UUID transactionId,
        @NotBlank(message = "accountId es obligatorio") String accountId,
        String customerId,
        @NotNull(message = "transactionType es obligatorio") TransactionType transactionType,
        @NotNull(message = "amount es obligatorio") @Positive(message = "amount debe ser mayor a 0") BigDecimal amount,
        @NotBlank(message = "currency es obligatorio") @Size(min = 3, max = 3, message = "currency debe ser ISO-4217") String currency,
        @Size(min = 2, max = 2, message = "originCountry debe ser ISO-3166 alpha-2") String originCountry,
        @Size(min = 2, max = 2, message = "destinationCountry debe ser ISO-3166 alpha-2") String destinationCountry,
        String channel,
        String description) {

    public TransactionEvent toDomain() {
        return new TransactionEvent(eventId, eventType, occurredAt, transactionId, accountId, customerId,
                transactionType, amount, currency, originCountry, destinationCountry, channel, description);
    }
}
