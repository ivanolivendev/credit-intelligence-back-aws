package com.creditintelligence.core;

import org.springframework.stereotype.Component;

@Component
class LocalBedrockMock implements ExplanationPort { @Override public String explain(FinancialAnalysis analysis) { return "Local explanation for calculated capacity " + analysis.capacity(); } }
