package com.mitocode.system.frauddetectorservice.domain.service.rules;

import java.util.Optional;

import com.mitocode.system.frauddetectorservice.domain.model.FraudRuleMatch;
import com.mitocode.system.frauddetectorservice.domain.model.Severity;
import com.mitocode.system.frauddetectorservice.domain.model.TransactionEvent;
import com.mitocode.system.frauddetectorservice.domain.model.TransactionType;
import com.mitocode.system.frauddetectorservice.domain.service.FraudRule;

public class InternationalTransferRule implements FraudRule {

    public static final String CODE = "INTERNATIONAL_TRANSFER";

    private final String homeCountry;

    public InternationalTransferRule(String homeCountry) {
        this.homeCountry = homeCountry;
    }

    @Override
    public String code() {
        return CODE;
    }

    @Override
    public Optional<FraudRuleMatch> evaluate(TransactionEvent event) {
        if (event.transactionType() != TransactionType.TRANSFER) {
            return Optional.empty();
        }
        String origin = event.originCountry();
        String destination = event.destinationCountry();
        // Internacional = país de origen y destino distintos; homeCountry queda disponible para reglas futuras
        if (origin == null || destination == null || origin.equalsIgnoreCase(destination)) {
            return Optional.empty();
        }
        return Optional.of(new FraudRuleMatch(
                CODE,
                "Transferencia internacional",
                Severity.MEDIUM,
                "Transferencia internacional de %s a %s por %s %s"
                        .formatted(origin, destination,
                                event.amount().stripTrailingZeros().toPlainString(), event.currency())));
    }
}
