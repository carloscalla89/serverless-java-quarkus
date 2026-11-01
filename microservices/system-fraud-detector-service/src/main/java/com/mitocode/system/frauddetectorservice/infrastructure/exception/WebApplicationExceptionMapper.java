package com.mitocode.system.frauddetectorservice.infrastructure.exception;

import com.mitocode.system.frauddetectorservice.domain.dto.ErrorResponseDto;

import jakarta.ws.rs.WebApplicationException;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriInfo;
import jakarta.ws.rs.ext.ExceptionMapper;
import jakarta.ws.rs.ext.Provider;

// Obligatorio: sin él, los 404/405 del framework caerían en el mapper genérico como 500.
@Provider
public class WebApplicationExceptionMapper implements ExceptionMapper<WebApplicationException> {

    @Context
    UriInfo uriInfo;

    @Override
    public Response toResponse(WebApplicationException exception) {
        int status = exception.getResponse().getStatus();
        Response.Status type = Response.Status.fromStatusCode(status);
        String error = type != null ? type.getReasonPhrase() : "Error";
        String message = exception.getMessage() != null ? exception.getMessage() : error;
        ErrorResponseDto body = ErrorResponseDto.of(status, error, message, uriInfo.getPath(), null);
        return Response.status(status).entity(body).build();
    }
}
