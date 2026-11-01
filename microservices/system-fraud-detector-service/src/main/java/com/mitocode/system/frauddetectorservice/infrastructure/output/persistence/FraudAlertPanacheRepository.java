package com.mitocode.system.frauddetectorservice.infrastructure.output.persistence;

import java.time.OffsetDateTime;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;

import com.mitocode.system.frauddetectorservice.domain.model.AlertStatus;

import io.quarkus.hibernate.orm.panache.PanacheQuery;
import io.quarkus.hibernate.orm.panache.PanacheRepositoryBase;
import jakarta.enterprise.context.ApplicationScoped;

@ApplicationScoped
public class FraudAlertPanacheRepository implements PanacheRepositoryBase<FraudAlertEntity, UUID> {

    // Devuelve PanacheQuery para que el adaptador pueda paginar y contar
    public PanacheQuery<FraudAlertEntity> findFiltered(AlertStatus status, String accountId) {
        StringBuilder jpql = new StringBuilder("1 = 1");
        Map<String, Object> params = new HashMap<>();
        if (status != null) {
            jpql.append(" and status = :status");
            params.put("status", status);
        }
        if (accountId != null && !accountId.isBlank()) {
            jpql.append(" and accountId = :accountId");
            params.put("accountId", accountId);
        }
        jpql.append(" order by detectedAt desc");
        return find(jpql.toString(), params);
    }

    public long countByAccountIdAndDetectedAtAfter(String accountId, OffsetDateTime after) {
        return count("accountId = ?1 and detectedAt >= ?2", accountId, after);
    }
}
