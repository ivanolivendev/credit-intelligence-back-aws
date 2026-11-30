package com.creditintelligence.core;

import java.math.BigDecimal;
import java.math.RoundingMode;

public record FinancialAnalysis(BigDecimal disposableIncome, BigDecimal capacity, BigDecimal debtToIncomeRatio, String decision) {
    public static FinancialAnalysis calculate(FinancialInputs inputs) {
        if (inputs == null || inputs.monthlyIncome() == null || inputs.monthlyExpenses() == null
                || inputs.monthlyObligations() == null || inputs.requestedInstallment() == null
                || inputs.monthlyIncome().signum() < 0 || inputs.monthlyExpenses().signum() < 0
                || inputs.monthlyObligations().signum() < 0 || inputs.requestedInstallment().signum() < 0) {
            throw new IllegalArgumentException("Financial inputs must be present and non-negative");
        }
        BigDecimal disposable = inputs.monthlyIncome().subtract(inputs.monthlyExpenses()).subtract(inputs.monthlyObligations());
        BigDecimal capacity = disposable.subtract(inputs.requestedInstallment());
        BigDecimal dti = inputs.monthlyIncome().signum() == 0 ? BigDecimal.ZERO.setScale(4) : inputs.monthlyObligations().add(inputs.requestedInstallment()).divide(inputs.monthlyIncome(), 4, RoundingMode.HALF_UP);
        return new FinancialAnalysis(disposable.setScale(2), capacity.setScale(2), dti, null);
    }
}
