package com.mitocode.system.frauddetectorservice.domain.dto;

import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.List;

import io.quarkus.runtime.annotations.RegisterForReflection;

// Contrato de error único; lo construyen los mappers de infrastructure/exception.
@RegisterForReflection
public record ErrorResponseDto(
        OffsetDateTime timestamp,
        int status,
        String error,
        String message,
        String path,
        List<FieldError> errors) {

    @RegisterForReflection
    public record FieldError(String field, String message) {
    }

    public static ErrorResponseDto of(int status, String error, String message,
                                      String path, List<FieldError> errors) {
        return new ErrorResponseDto(OffsetDateTime.now(ZoneOffset.UTC), status, error, message, path, errors);
    }
}
