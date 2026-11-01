package com.mitocode.system.frauddetectorservice.application;

import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import com.mitocode.system.frauddetectorservice.domain.dto.FraudAlertDto;
import com.mitocode.system.frauddetectorservice.domain.dto.GenericResponseDto;
import com.mitocode.system.frauddetectorservice.domain.model.AlertStatus;
import com.mitocode.system.frauddetectorservice.domain.model.FraudAlert;
import com.mitocode.system.frauddetectorservice.domain.model.PageResult;
import com.mitocode.system.frauddetectorservice.domain.service.FraudAlertRepository;

import jakarta.enterprise.context.ApplicationScoped;
import lombok.RequiredArgsConstructor;

// El caso de uso construye el GenericResponseDto: el resource solo transporta.
@ApplicationScoped
@RequiredArgsConstructor
public class GetFraudAlertsUseCase {

    private static final int HTTP_OK = 200;

    private final FraudAlertRepository repository;

    public GenericResponseDto<List<FraudAlertDto>> findAll(int page, int size, AlertStatus status, String accountId) {
        PageResult<FraudAlert> result = repository.findAll(page, size, status, accountId);
        List<FraudAlertDto> data = result.content().stream().map(FraudAlertDto::from).toList();
        return GenericResponseDto.paged(HTTP_OK, data, result.page(), result.totalPages(), result.totalElements());
    }

    public Optional<GenericResponseDto<FraudAlertDto>> findById(UUID id) {
        return repository.findById(id)
                .map(alert -> GenericResponseDto.of(HTTP_OK, FraudAlertDto.from(alert)));
    }

    public Optional<GenericResponseDto<FraudAlertDto>> updateStatus(UUID id, AlertStatus status) {
        return repository.updateStatus(id, status, OffsetDateTime.now(ZoneOffset.UTC))
                .map(alert -> GenericResponseDto.of(HTTP_OK, FraudAlertDto.from(alert)));
    }
}
