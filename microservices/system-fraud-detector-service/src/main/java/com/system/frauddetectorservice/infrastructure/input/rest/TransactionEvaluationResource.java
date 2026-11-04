package com.system.frauddetectorservice.infrastructure.input.rest;

import java.net.URI;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import com.system.frauddetectorservice.application.EvaluateTransactionUseCase;
import com.system.frauddetectorservice.domain.dto.EvaluatedAlertDto;
import com.system.frauddetectorservice.domain.dto.GenericResponseDto;
import com.system.frauddetectorservice.domain.dto.TransactionEvaluationResponseDto;
import com.system.frauddetectorservice.domain.dto.TransactionEventDto;
import com.system.frauddetectorservice.domain.model.FraudAlert;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotNull;
import jakarta.ws.rs.Consumes;
import jakarta.ws.rs.HeaderParam;
import jakarta.ws.rs.POST;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.Produces;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;

// Adaptador de entrada HTTP que reemplaza al consumidor Kafka: evalúa una
// transacción de forma síncrona y persiste las alertas de fraude. Es el disparador
// request-driven que permite desplegar el servicio como Knative Service con scale-to-zero.
@Path("/transactions")
@Produces(MediaType.APPLICATION_JSON)
@Consumes(MediaType.APPLICATION_JSON)
public class TransactionEvaluationResource {

    private static final int HTTP_OK = 200;
    private static final int HTTP_CREATED = 201;
    private static final Pattern TRACEPARENT_PATTERN =
            Pattern.compile("^00-([0-9a-f]{32})-[0-9a-f]{16}-[0-9a-f]{2}$");

    private final EvaluateTransactionUseCase evaluateTransactionUseCase;

    public TransactionEvaluationResource(EvaluateTransactionUseCase evaluateTransactionUseCase) {
        this.evaluateTransactionUseCase = evaluateTransactionUseCase;
    }

    @POST
    @Path("/evaluate")
    public Response evaluate(
            @HeaderParam("traceparent") String traceParent,
            @Valid @NotNull(message = "El cuerpo de la transacción es obligatorio") TransactionEventDto transaction) {
        String traceId = extractTraceId(traceParent);
        List<FraudAlert> alerts = evaluateTransactionUseCase.evaluate(transaction.toDomain(), traceId);
        List<EvaluatedAlertDto> alertDtos = alerts.stream().map(EvaluatedAlertDto::from).toList();
        TransactionEvaluationResponseDto data = new TransactionEvaluationResponseDto(
                transaction.eventId(), transaction.transactionId(), alertDtos);
        if (alertDtos.isEmpty()) {
            // Transacción válida sin fraude (o evento ya procesado): no se creó nada,
            // pero se devuelve el contexto del evento evaluado dentro de data.
            return Response.status(HTTP_OK)
                    .entity(GenericResponseDto.of(HTTP_OK, data))
                    .build();
        }
        return Response.status(HTTP_CREATED)
                .location(URI.create("/alerts/" + alertDtos.get(0).id()))
                .entity(GenericResponseDto.of(HTTP_CREATED, data))
                .build();
    }

    private static String extractTraceId(String traceParent) {
        if (traceParent == null) {
            return null;
        }
        Matcher matcher = TRACEPARENT_PATTERN.matcher(traceParent);
        return matcher.matches() ? matcher.group(1) : null;
    }
}
