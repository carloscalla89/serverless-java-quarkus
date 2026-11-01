package com.mitocode.system.frauddetectorservice.infrastructure.input.kafka;

import java.util.List;
import java.util.Set;
import java.util.concurrent.CompletionStage;
import java.util.stream.Collectors;

import org.eclipse.microprofile.reactive.messaging.Incoming;
import org.eclipse.microprofile.reactive.messaging.Message;
import org.jboss.logmanager.MDC;

import com.mitocode.system.frauddetectorservice.application.EvaluateTransactionUseCase;
import com.mitocode.system.frauddetectorservice.domain.dto.TransactionEventDto;
import com.mitocode.system.frauddetectorservice.domain.model.FraudAlert;

import io.smallrye.reactive.messaging.annotations.Blocking;
import jakarta.enterprise.context.ApplicationScoped;
import jakarta.validation.ConstraintViolation;
import jakarta.validation.Validator;
import lombok.extern.slf4j.Slf4j;

// Adaptador de entrada Kafka. Cuando el método consume Message<T> la firma debe devolver
// CompletionStage; @Blocking fuerza la ejecución en un worker thread porque Panache es bloqueante.
// nack(e) activa la estrategia de fallo: reintentos y luego la DLQ.
@Slf4j
@ApplicationScoped
public class TransactionEventConsumer {

    private final EvaluateTransactionUseCase evaluateTransactionUseCase;
    private final Validator validator;

    public TransactionEventConsumer(EvaluateTransactionUseCase evaluateTransactionUseCase, Validator validator) {
        this.evaluateTransactionUseCase = evaluateTransactionUseCase;
        this.validator = validator;
    }

    @Incoming("transactions-in")
    @Blocking
    public CompletionStage<Void> consume(Message<TransactionEventDto> message) {
        String traceParent = TraceHeaderExtractor.extractTraceParent(message);
        String traceId = TraceHeaderExtractor.extractTraceId(traceParent);
        if (traceId != null) {
            MDC.put("traceId", traceId);
        }
        try {
            TransactionEventDto dto = message.getPayload();
            log.info("[START] - EVENT - eventId {}", dto != null ? dto.eventId() : "sin payload");
            validate(dto);
            List<FraudAlert> alerts = evaluateTransactionUseCase.evaluate(dto.toDomain(), traceId);
            log.info("[END] - EVENT - eventId {}, alertas creadas: {}", dto.eventId(), alerts.size());
            return message.ack();
        } catch (RuntimeException e) {
            log.error("[ERROR] - EVENT - fallo al procesar el evento", e);
            return message.nack(e);
        } finally {
            MDC.remove("traceId");
        }
    }

    private void validate(TransactionEventDto dto) {
        if (dto == null) {
            throw new IllegalArgumentException("El evento no tiene payload");
        }
        Set<ConstraintViolation<TransactionEventDto>> violations = validator.validate(dto);
        if (!violations.isEmpty()) {
            String errors = violations.stream()
                    .map(v -> v.getPropertyPath() + ": " + v.getMessage())
                    .sorted()
                    .collect(Collectors.joining("; "));
            throw new IllegalArgumentException("Evento inválido: " + errors);
        }
    }
}
