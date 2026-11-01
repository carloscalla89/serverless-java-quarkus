package com.mitocode.system.frauddetectorservice.domain.service.rules;

import java.time.Duration;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.Optional;
import java.util.function.BiFunction;

import com.mitocode.system.frauddetectorservice.domain.model.FraudRuleMatch;
import com.mitocode.system.frauddetectorservice.domain.model.Severity;
import com.mitocode.system.frauddetectorservice.domain.model.TransactionEvent;
import com.mitocode.system.frauddetectorservice.domain.service.FraudRule;

// Regla de velocidad: consulta alertas previas de la cuenta a través de una función
// inyectada, para que el dominio no dependa del puerto de persistencia.
public class RapidSuccessionRule implements FraudRule {

    public static final String CODE = "RAPID_SUCCESSION";

    private final int maxAlerts;
    private final Duration window;
    private final BiFunction<String, OffsetDateTime, Long> alertCounter;

    public RapidSuccessionRule(int maxAlerts, Duration window,
                               BiFunction<String, OffsetDateTime, Long> alertCounter) {
        this.maxAlerts = maxAlerts;
        this.window = window;
        this.alertCounter = alertCounter;
    }

    @Override
    public String code() {
        return CODE;
    }

    @Override
    public Optional<FraudRuleMatch> evaluate(TransactionEvent event) {
        OffsetDateTime after = OffsetDateTime.now(ZoneOffset.UTC).minus(window);
        long count = alertCounter.apply(event.accountId(), after);
        if (count >= maxAlerts) {
            return Optional.of(new FraudRuleMatch(
                    CODE,
                    "Alertas en rápida sucesión",
                    Severity.HIGH,
                    "La cuenta %s acumula %d alertas en los últimos %d minutos"
                            .formatted(event.accountId(), count + 1, window.toMinutes())));
        }
        return Optional.empty();
    }
}
