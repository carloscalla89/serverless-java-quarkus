package com.mitocode.system.frauddetectorservice.domain.dto;

import java.util.List;

import com.fasterxml.jackson.annotation.JsonInclude;

import io.quarkus.runtime.annotations.RegisterForReflection;

// Contrato de respuesta exitosa único; NON_NULL oculta la paginación cuando no aplica.
@RegisterForReflection
@JsonInclude(JsonInclude.Include.NON_NULL)
public record GenericResponseDto<T>(
        T data,
        Integer statusCode,
        Integer currentPage,
        Integer totalPages,
        Integer totalElements) {

    public static <T> GenericResponseDto<T> of(int statusCode, T data) {
        return new GenericResponseDto<>(data, statusCode, null, null, null);
    }

    public static <T> GenericResponseDto<List<T>> paged(int statusCode, List<T> data,
                                                        int currentPage, int totalPages, long totalElements) {
        return new GenericResponseDto<>(data, statusCode, currentPage, totalPages, (int) totalElements);
    }
}
