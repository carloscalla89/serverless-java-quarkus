package com.mitocode.system.frauddetectorservice.infrastructure.exception;

import com.mitocode.system.frauddetectorservice.domain.dto.ErrorResponseDto;

import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriInfo;
import jakarta.ws.rs.ext.ExceptionMapper;
import jakarta.ws.rs.ext.Provider;
import lombok.extern.slf4j.Slf4j;

@Slf4j
@Provider
public class GenericExceptionMapper implements ExceptionMapper<Exception> {

    @Context
    UriInfo uriInfo;

    @Override
    public Response toResponse(Exception exception) {
        // El detalle va al log; al cliente solo se le devuelve un mensaje genérico
        log.error("Error no controlado en {}", uriInfo.getPath(), exception);
        ErrorResponseDto body = ErrorResponseDto.of(
                Response.Status.INTERNAL_SERVER_ERROR.getStatusCode(), "Internal Server Error",
                "Error interno del servidor", uriInfo.getPath(), null);
        return Response.status(Response.Status.INTERNAL_SERVER_ERROR).entity(body).build();
    }
}
