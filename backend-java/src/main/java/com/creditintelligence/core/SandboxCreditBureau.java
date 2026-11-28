package com.creditintelligence.core;

import org.springframework.stereotype.Component;

@Component
class SandboxCreditBureau implements CreditBureauPort {
    @Override public BureauResult consult(String proposalId) { if (proposalId.startsWith("unavailable-")) throw new BureauUnavailableException(); return new BureauResult("AVAILABLE", "sandbox-" + proposalId); }
}
