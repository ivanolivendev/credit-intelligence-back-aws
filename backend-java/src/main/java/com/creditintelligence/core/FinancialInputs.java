package com.creditintelligence.core;

import java.math.BigDecimal;

public record FinancialInputs(BigDecimal monthlyIncome, BigDecimal monthlyExpenses, BigDecimal monthlyObligations, BigDecimal requestedInstallment) { }
