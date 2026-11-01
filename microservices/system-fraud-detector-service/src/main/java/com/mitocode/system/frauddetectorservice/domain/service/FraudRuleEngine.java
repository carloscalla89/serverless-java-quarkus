package com.mitocode.system.frauddetectorservice.domain.service;

import java.util.List;
import java.util.Optional;

import com.mitocode.system.frauddetectorservice.domain.model.FraudRuleMatch;
import com.mitocode.system.frauddetectorservice.domain.model.TransactionEvent;

// Servicio de dominio puro: sin framework, testeable sin Quarkus.
public class FraudRuleEngine {

    private final List<FraudRule> rules;

    public FraudRuleEngine(List<FraudRule> rules) {
        this.rules = List.copyOf(rules);
    }

    public List<FraudRuleMatch> evaluate(TransactionEvent event) {
        return rules.stream()
                .map(rule -> rule.evaluate(event))
                .flatMap(Optional::stream)
                .toList();
    }
}
