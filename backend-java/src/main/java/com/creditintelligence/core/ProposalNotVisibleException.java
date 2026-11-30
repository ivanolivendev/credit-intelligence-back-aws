package com.creditintelligence.core;

class ProposalNotVisibleException extends RuntimeException {
    ProposalNotVisibleException() {
        super("Proposal is not visible");
    }
}
