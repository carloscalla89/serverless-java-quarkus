package com.mitocode.system.frauddetectorservice.infrastructure.input.rest;

import java.net.URI;
import java.util.List;
import java.util.Locale;
import java.util.UUID;

import com.mitocode.system.frauddetectorservice.application.GetFraudAlertsUseCase;
import com.mitocode.system.frauddetectorservice.domain.dto.FraudAlertDto;
import com.mitocode.system.frauddetectorservice.domain.dto.GenericResponseDto;
import com.mitocode.system.frauddetectorservice.domain.dto.UpdateAlertStatusRequest;
import com.mitocode.system.frauddetectorservice.domain.model.AlertStatus;

import jakarta.validation.Valid;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotNull;
import jakarta.ws.rs.Consumes;
import jakarta.ws.rs.DefaultValue;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.NotFoundException;
import jakarta.ws.rs.PATCH;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.PathParam;
import jakarta.ws.rs.Produces;
import jakarta.ws.rs.QueryParam;
import jakarta.ws.rs.BadRequestException;
import jakarta.ws.rs.core.MediaType;
import jakarta.ws.rs.core.Response;

// El resource no mapea ni calcula: transporta el DTO y toma el HTTP status del response.
@Path("/alerts")
@Produces(MediaType.APPLICATION_JSON)
@Consumes(MediaType.APPLICATION_JSON)
public class FraudAlertResource {

    private final GetFraudAlertsUseCase getFraudAlertsUseCase;

    public FraudAlertResource(GetFraudAlertsUseCase getFraudAlertsUseCase) {
        this.getFraudAlertsUseCase = getFraudAlertsUseCase;
    }

    @GET
    public Response findAll(
            @QueryParam("page") @DefaultValue("1") @Min(value = 1, message = "page debe ser mayor o igual a 1") int page,
            @QueryParam("size") @DefaultValue("10") @Min(value = 1, message = "size debe ser mayor o igual a 1")
            @Max(value = 100, message = "size debe ser menor o igual a 100") int size,
            @QueryParam("status") String status,
            @QueryParam("accountId") String accountId) {
        GenericResponseDto<List<FraudAlertDto>> response =
                getFraudAlertsUseCase.findAll(page, size, parseStatus(status), accountId);
        return Response.status(response.statusCode()).entity(response).build();
    }

    @GET
    @Path("/{id}")
    public Response findById(
            @PathParam("id") @org.hibernate.validator.constraints.UUID(message = "id debe ser un UUID válido") String id) {
        return getFraudAlertsUseCase.findById(UUID.fromString(id))
                .map(response -> Response.status(response.statusCode()).entity(response).build())
                .orElseThrow(() -> new NotFoundException("Alerta no encontrada: " + id));
    }

    @PATCH
    @Path("/{id}/status")
    public Response updateStatus(
            @PathParam("id") @org.hibernate.validator.constraints.UUID(message = "id debe ser un UUID válido") String id,
            @Valid @NotNull(message = "El cuerpo de la solicitud es obligatorio") UpdateAlertStatusRequest request) {
        if (request.status() == AlertStatus.OPEN) {
            throw new BadRequestException("No se puede volver al estado OPEN");
        }
        return getFraudAlertsUseCase.updateStatus(UUID.fromString(id), request.status())
                .map(response -> Response.status(response.statusCode())
                        .location(URI.create("/alerts/" + id))
                        .entity(response)
                        .build())
                .orElseThrow(() -> new NotFoundException("Alerta no encontrada: " + id));
    }

    private static AlertStatus parseStatus(String status) {
        if (status == null || status.isBlank()) {
            return null;
        }
        try {
            return AlertStatus.valueOf(status.trim().toUpperCase(Locale.ROOT));
        } catch (IllegalArgumentException e) {
            throw new BadRequestException("status inválido: " + status);
        }
    }
}
