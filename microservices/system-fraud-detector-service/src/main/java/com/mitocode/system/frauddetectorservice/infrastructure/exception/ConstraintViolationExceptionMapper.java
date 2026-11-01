package com.mitocode.system.frauddetectorservice.infrastructure.exception;

import java.util.Comparator;
import java.util.List;

import com.mitocode.system.frauddetectorservice.domain.dto.ErrorResponseDto;

import jakarta.validation.ConstraintViolationException;
import jakarta.validation.Path;
import jakarta.ws.rs.core.Context;
import jakarta.ws.rs.core.Response;
import jakarta.ws.rs.core.UriInfo;
import jakarta.ws.rs.ext.ExceptionMapper;
import jakarta.ws.rs.ext.Provider;

@Provider
public class ConstraintViolationExceptionMapper implements ExceptionMapper<ConstraintViolationException> {

    @Context
    UriInfo uriInfo;

    @Override
    public Response toResponse(ConstraintViolationException exception) {
        List<ErrorResponseDto.FieldError> errors = exception.getConstraintViolations().stream()
                .map(violation -> new ErrorResponseDto.FieldError(
                        lastNode(violation.getPropertyPath()), violation.getMessage()))
                .sorted(Comparator.comparing(ErrorResponseDto.FieldError::field))
                .toList();
        ErrorResponseDto body = ErrorResponseDto.of(
                Response.Status.BAD_REQUEST.getStatusCode(), "Bad Request",
                "Error de validación", uriInfo.getPath(), errors);
        return Response.status(Response.Status.BAD_REQUEST).entity(body).build();
    }

    private static String lastNode(Path path) {
        String last = null;
        for (Path.Node node : path) {
            last = node.getName();
        }
        return last == null ? path.toString() : last;
    }
}
