package com.mitocode.system.frauddetectorservice.domain.dto;

import com.mitocode.system.frauddetectorservice.domain.model.AlertStatus;

import io.quarkus.runtime.annotations.RegisterForReflection;
import jakarta.validation.constraints.NotNull;

@RegisterForReflection
public record UpdateAlertStatusRequest(
        @NotNull(message = "status es obligatorio") AlertStatus status) {
}
