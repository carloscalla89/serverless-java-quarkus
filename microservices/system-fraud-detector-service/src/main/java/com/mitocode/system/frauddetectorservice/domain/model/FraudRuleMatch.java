package com.mitocode.system.frauddetectorservice.domain.model;

public record FraudRuleMatch(
        String ruleCode,
        String ruleName,
        Severity severity,
        String description) {
}
