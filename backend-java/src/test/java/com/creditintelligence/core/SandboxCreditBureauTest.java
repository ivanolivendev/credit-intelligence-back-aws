package com.creditintelligence.core;

import static org.junit.jupiter.api.Assertions.*;
import org.junit.jupiter.api.Test;

class SandboxCreditBureauTest {
    private final CreditBureauPort bureau = new SandboxCreditBureau();
    @Test void returns_synthetic_reference() { assertEquals("AVAILABLE", bureau.consult("proposal-1").status()); }
    @Test void signals_controlled_unavailability() { assertThrows(BureauUnavailableException.class, () -> bureau.consult("unavailable-1")); }
}
