package com.creditintelligence.core;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import java.math.BigDecimal;
import org.junit.jupiter.api.Test;

class FinancialAnalysisTest {
    @Test void calculates_capacity_and_debt_to_income_without_decision() {
        FinancialAnalysis analysis = FinancialAnalysis.calculate(new FinancialInputs(new BigDecimal("5000"), new BigDecimal("1200"), new BigDecimal("800"), new BigDecimal("1000")));
        assertEquals(new BigDecimal("2000.00"), analysis.capacity());
        assertEquals(new BigDecimal("0.3600"), analysis.debtToIncomeRatio());
        assertEquals(null, analysis.decision());
    }
    @Test void keeps_debt_to_income_defined_when_income_is_zero() {
        FinancialAnalysis analysis = FinancialAnalysis.calculate(new FinancialInputs(BigDecimal.ZERO, BigDecimal.ZERO, BigDecimal.ZERO, BigDecimal.ZERO));
        assertEquals(new BigDecimal("0.0000"), analysis.debtToIncomeRatio());
    }

    @Test void rejects_missing_and_negative_financial_inputs() {
        assertThrows(IllegalArgumentException.class, () -> FinancialAnalysis.calculate(null));
        assertThrows(IllegalArgumentException.class, () -> FinancialAnalysis.calculate(new FinancialInputs(null, BigDecimal.ZERO, BigDecimal.ZERO, BigDecimal.ZERO)));
        assertThrows(IllegalArgumentException.class, () -> FinancialAnalysis.calculate(new FinancialInputs(BigDecimal.ZERO, null, BigDecimal.ZERO, BigDecimal.ZERO)));
        assertThrows(IllegalArgumentException.class, () -> FinancialAnalysis.calculate(new FinancialInputs(BigDecimal.ZERO, BigDecimal.ZERO, null, BigDecimal.ZERO)));
        assertThrows(IllegalArgumentException.class, () -> FinancialAnalysis.calculate(new FinancialInputs(BigDecimal.ZERO, BigDecimal.ZERO, BigDecimal.ZERO, null)));

        BigDecimal negative = new BigDecimal("-1");
        assertThrows(IllegalArgumentException.class, () -> FinancialAnalysis.calculate(new FinancialInputs(negative, BigDecimal.ZERO, BigDecimal.ZERO, BigDecimal.ZERO)));
        assertThrows(IllegalArgumentException.class, () -> FinancialAnalysis.calculate(new FinancialInputs(BigDecimal.ZERO, negative, BigDecimal.ZERO, BigDecimal.ZERO)));
        assertThrows(IllegalArgumentException.class, () -> FinancialAnalysis.calculate(new FinancialInputs(BigDecimal.ZERO, BigDecimal.ZERO, negative, BigDecimal.ZERO)));
        assertThrows(IllegalArgumentException.class, () -> FinancialAnalysis.calculate(new FinancialInputs(BigDecimal.ZERO, BigDecimal.ZERO, BigDecimal.ZERO, negative)));
    }
}
