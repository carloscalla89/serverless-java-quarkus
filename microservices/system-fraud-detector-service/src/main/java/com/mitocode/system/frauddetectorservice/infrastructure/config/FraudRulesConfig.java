package com.mitocode.system.frauddetectorservice.infrastructure.config;

import java.math.BigDecimal;

import io.smallrye.config.ConfigMapping;

@ConfigMapping(prefix = "fraud.rules")
public interface FraudRulesConfig {

    HighAmount highAmount();

    InternationalTransfer internationalTransfer();

    Velocity velocity();

    interface HighAmount {
        boolean enabled();

        BigDecimal threshold();

        String currency();
    }

    interface InternationalTransfer {
        boolean enabled();

        String homeCountry();
    }

    interface Velocity {
        boolean enabled();

        int maxAlerts();

        int windowMinutes();
    }
}
