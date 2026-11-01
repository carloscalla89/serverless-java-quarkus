package com.mitocode.system.frauddetectorservice.domain.service.rules;

import java.math.BigDecimal;
import java.util.Optional;

import com.mitocode.system.frauddetectorservice.domain.model.FraudRuleMatch;
import com.mitocode.system.frauddetectorservice.domain.model.Severity;
import com.mitocode.system.frauddetectorservice.domain.model.TransactionEvent;
import com.mitocode.system.frauddetectorservice.domain.service.FraudRule;

public class HighAmountRule implements FraudRule {

    public static final String CODE = "HIGH_AMOUNT";

    private final BigDecimal threshold;
    private final String currency;

    public HighAmountRule(BigDecimal threshold, String currency) {
        this.threshold = threshold;
        this.currency = currency;
    }

    @Override
    public String code() {
        return CODE;
    }

    @Override
    public Optional<FraudRuleMatch> evaluate(TransactionEvent event) {
        // El umbral solo aplica cuando la moneda del evento coincide con la configurada
        if (!currency.equalsIgnoreCase(event.currency())) {
            return Optional.empty();
        }
        if (event.amount().compareTo(threshold) > 0) {
            return Optional.of(new FraudRuleMatch(
                    CODE,
                    "Monto alto",
                    Severity.HIGH,
                    "Transacción de %s %s supera el umbral de %s %s"
                            .formatted(event.amount().stripTrailingZeros().toPlainString(), event.currency(),
                                    threshold.stripTrailingZeros().toPlainString(), currency)));
        }
        return Optional.empty();
    }
}
