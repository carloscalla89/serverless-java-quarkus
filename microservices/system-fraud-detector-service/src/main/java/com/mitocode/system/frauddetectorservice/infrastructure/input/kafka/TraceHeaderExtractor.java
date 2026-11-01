package com.mitocode.system.frauddetectorservice.infrastructure.input.kafka;

import java.nio.charset.StandardCharsets;

import org.eclipse.microprofile.reactive.messaging.Message;

import io.smallrye.reactive.messaging.kafka.api.IncomingKafkaRecordMetadata;

// Extrae el traceparent W3C de los headers del mensaje Kafka; tolera ausencia y valores inválidos.
public final class TraceHeaderExtractor {

    private static final String TRACEPARENT_HEADER = "traceparent";

    private TraceHeaderExtractor() {
    }

    public static String extractTraceParent(Message<?> message) {
        return message.getMetadata(IncomingKafkaRecordMetadata.class)
                .map(metadata -> metadata.getHeaders().lastHeader(TRACEPARENT_HEADER))
                .map(header -> new String(header.value(), StandardCharsets.UTF_8))
                .orElse(null);
    }

    public static String extractTraceId(String traceParent) {
        // Formato W3C: 00-<traceId 32 hex>-<spanId 16 hex>-<flags>
        if (traceParent == null) {
            return null;
        }
        String[] parts = traceParent.split("-");
        if (parts.length != 4 || parts[1].length() != 32) {
            return null;
        }
        return parts[1];
    }
}
