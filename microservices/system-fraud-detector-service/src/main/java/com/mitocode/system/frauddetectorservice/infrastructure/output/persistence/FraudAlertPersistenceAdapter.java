package com.mitocode.system.frauddetectorservice.infrastructure.output.persistence;

import java.time.OffsetDateTime;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import com.mitocode.system.frauddetectorservice.domain.model.AlertStatus;
import com.mitocode.system.frauddetectorservice.domain.model.FraudAlert;
import com.mitocode.system.frauddetectorservice.domain.model.PageResult;
import com.mitocode.system.frauddetectorservice.domain.service.FraudAlertRepository;

import io.quarkus.hibernate.orm.panache.PanacheQuery;
import io.quarkus.panache.common.Page;
import jakarta.enterprise.context.ApplicationScoped;
import jakarta.persistence.EntityManager;
import jakarta.transaction.Transactional;
import lombok.RequiredArgsConstructor;

// Adaptador del puerto FraudAlertRepository. @Transactional va solo en los métodos de escritura.
@ApplicationScoped
@RequiredArgsConstructor
public class FraudAlertPersistenceAdapter implements FraudAlertRepository {

    private static final String INSERT_IF_ABSENT = """
            INSERT INTO fraud_alert (id, event_id, transaction_id, account_id, customer_id, rule_code, rule_name,
                                     severity, amount, currency, transaction_type, origin_country, destination_country,
                                     description, status, event_occurred_at, detected_at, trace_id, created_at)
            VALUES (:id, :eventId, :transactionId, :accountId, :customerId, :ruleCode, :ruleName,
                    :severity, :amount, :currency, :transactionType, :originCountry, :destinationCountry,
                    :description, :status, :eventOccurredAt, :detectedAt, :traceId, :createdAt)
            ON CONFLICT (event_id, rule_code) DO NOTHING
            """;

    private final EntityManager entityManager;
    private final FraudAlertPanacheRepository repository;

    @Override
    @Transactional
    public boolean saveIfAbsent(FraudAlert alert) {
        int rows = entityManager.createNativeQuery(INSERT_IF_ABSENT)
                .setParameter("id", alert.id())
                .setParameter("eventId", alert.eventId())
                .setParameter("transactionId", alert.transactionId())
                .setParameter("accountId", alert.accountId())
                .setParameter("customerId", alert.customerId())
                .setParameter("ruleCode", alert.ruleCode())
                .setParameter("ruleName", alert.ruleName())
                .setParameter("severity", alert.severity().name())
                .setParameter("amount", alert.amount())
                .setParameter("currency", alert.currency())
                .setParameter("transactionType", alert.transactionType())
                .setParameter("originCountry", alert.originCountry())
                .setParameter("destinationCountry", alert.destinationCountry())
                .setParameter("description", alert.description())
                .setParameter("status", alert.status().name())
                .setParameter("eventOccurredAt", alert.eventOccurredAt())
                .setParameter("detectedAt", alert.detectedAt())
                .setParameter("traceId", alert.traceId())
                .setParameter("createdAt", alert.createdAt())
                .executeUpdate();
        return rows > 0;
    }

    @Override
    public Optional<FraudAlert> findById(UUID id) {
        return repository.findByIdOptional(id).map(FraudAlertPersistenceAdapter::toDomain);
    }

    @Override
    public PageResult<FraudAlert> findAll(int page, int size, AlertStatus status, String accountId) {
        PanacheQuery<FraudAlertEntity> query = repository.findFiltered(status, accountId);
        // Page.of es 0-based y la API es 1-based
        List<FraudAlert> content = query.page(Page.of(page - 1, size)).list().stream()
                .map(FraudAlertPersistenceAdapter::toDomain)
                .toList();
        return new PageResult<>(content, page, size, query.count());
    }

    // Sin UPDATE explícito: Hibernate hace dirty checking de la entidad managed
    // y emite el UPDATE en el flush del commit de @Transactional.
    @Override
    @Transactional
    public Optional<FraudAlert> updateStatus(UUID id, AlertStatus status, OffsetDateTime updatedAt) {
        return repository.findByIdOptional(id).map(entity -> {
            entity.setStatus(status);
            entity.setUpdatedAt(updatedAt);
            return toDomain(entity);
        });
    }

    @Override
    public long countByAccountIdAndDetectedAtAfter(String accountId, OffsetDateTime after) {
        return repository.countByAccountIdAndDetectedAtAfter(accountId, after);
    }

    private static FraudAlert toDomain(FraudAlertEntity entity) {
        return new FraudAlert(
                entity.getId(),
                entity.getEventId(),
                entity.getTransactionId(),
                entity.getAccountId(),
                entity.getCustomerId(),
                entity.getRuleCode(),
                entity.getRuleName(),
                entity.getSeverity(),
                entity.getAmount(),
                entity.getCurrency(),
                entity.getTransactionType(),
                entity.getOriginCountry(),
                entity.getDestinationCountry(),
                entity.getDescription(),
                entity.getStatus(),
                entity.getEventOccurredAt(),
                entity.getDetectedAt(),
                entity.getTraceId(),
                entity.getCreatedAt(),
                entity.getUpdatedAt());
    }
}
