package com.mitocode.system.frauddetectorservice.infrastructure.input.kafka;

import com.mitocode.system.frauddetectorservice.domain.dto.TransactionEventDto;

import io.quarkus.kafka.client.serialization.ObjectMapperSerializer;

// Serializer del DTO del evento. Se usa para escribir el payload en la DLQ, de modo
// que un evento rechazado conserva su JSON y puede reprocesarse.
public class TransactionEventSerializer extends ObjectMapperSerializer<TransactionEventDto> {
}
