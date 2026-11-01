package com.mitocode.system.frauddetectorservice.infrastructure.config;

import java.time.Duration;
import java.util.ArrayList;
import java.util.List;

import com.mitocode.system.frauddetectorservice.domain.service.FraudAlertRepository;
import com.mitocode.system.frauddetectorservice.domain.service.FraudRule;
import com.mitocode.system.frauddetectorservice.domain.service.FraudRuleEngine;
import com.mitocode.system.frauddetectorservice.domain.service.rules.HighAmountRule;
import com.mitocode.system.frauddetectorservice.domain.service.rules.InternationalTransferRule;
import com.mitocode.system.frauddetectorservice.domain.service.rules.RapidSuccessionRule;

import jakarta.enterprise.context.ApplicationScoped;
import jakarta.enterprise.inject.Produces;
import jakarta.inject.Singleton;

// Cablea la configuración con las reglas del dominio sin acoplar el dominio al framework.
@ApplicationScoped
public class FraudRuleProducer {

    @Produces
    @Singleton
    public FraudRuleEngine fraudRuleEngine(FraudRulesConfig config, FraudAlertRepository repository) {
        List<FraudRule> rules = new ArrayList<>();
        if (config.highAmount().enabled()) {
            rules.add(new HighAmountRule(config.highAmount().threshold(), config.highAmount().currency()));
        }
        if (config.internationalTransfer().enabled()) {
            rules.add(new InternationalTransferRule(config.internationalTransfer().homeCountry()));
        }
        if (config.velocity().enabled()) {
            rules.add(new RapidSuccessionRule(
                    config.velocity().maxAlerts(),
                    Duration.ofMinutes(config.velocity().windowMinutes()),
                    repository::countByAccountIdAndDetectedAtAfter));
        }
        return new FraudRuleEngine(rules);
    }
}
