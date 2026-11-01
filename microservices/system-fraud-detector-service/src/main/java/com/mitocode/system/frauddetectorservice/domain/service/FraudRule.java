package com.mitocode.system.frauddetectorservice.domain.service;

import java.util.Optional;

import com.mitocode.system.frauddetectorservice.domain.model.FraudRuleMatch;
import com.mitocode.system.frauddetectorservice.domain.model.TransactionEvent;

// Contrato de una regla de fraude: agregar una regla nueva no toca el caso de uso.
public interface FraudRule {

    String code();

    Optional<FraudRuleMatch> evaluate(TransactionEvent event);
}
