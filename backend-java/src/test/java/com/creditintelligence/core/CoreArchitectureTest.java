package com.creditintelligence.core;

import static com.tngtech.archunit.lang.syntax.ArchRuleDefinition.noClasses;

import com.tngtech.archunit.junit.AnalyzeClasses;
import com.tngtech.archunit.junit.ArchTest;
import com.tngtech.archunit.lang.ArchRule;

@AnalyzeClasses(packages = "com.creditintelligence.core")
class CoreArchitectureTest {
    @ArchTest
    static final ArchRule financial_rule_is_independent_from_frameworks_and_aws = noClasses()
            .that().haveSimpleName("FinancialAnalysis")
            .should().dependOnClassesThat().resideInAnyPackage("org.springframework..", "software.amazon.awssdk..", "jakarta.persistence..");
}
