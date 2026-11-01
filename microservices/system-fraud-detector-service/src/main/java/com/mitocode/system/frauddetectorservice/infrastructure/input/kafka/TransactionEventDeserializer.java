package com.mitocode.system.frauddetectorservice.infrastructure.input.kafka;

import com.mitocode.system.frauddetectorservice.domain.dto.TransactionEventDto;

import io.quarkus.kafka.client.serialization.ObjectMapperDeserializer;

// ObjectMapperDeserializer necesita una subclase con el tipo concreto para Kafka;
// un JSON mal formado lanza DeserializationException y cae en la estrategia de fallo (DLQ).
public class TransactionEventDeserializer extends ObjectMapperDeserializer<TransactionEventDto> {

    public TransactionEventDeserializer() {
        super(TransactionEventDto.class);
    }
}
