package com.creditintelligence.core;

import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestControllerAdvice;

@RestControllerAdvice
class ApiErrors {
    @ExceptionHandler(BureauUnavailableException.class) @ResponseStatus(HttpStatus.SERVICE_UNAVAILABLE) void bureauUnavailable() { }
    @ExceptionHandler(InvalidBureauRequestException.class) @ResponseStatus(HttpStatus.BAD_REQUEST) void invalidBureauRequest() { }
    @ExceptionHandler(ProposalNotVisibleException.class) @ResponseStatus(HttpStatus.NOT_FOUND) void proposalNotVisible() { }
    @ExceptionHandler({IllegalArgumentException.class, IllegalStateException.class}) @ResponseStatus(HttpStatus.CONFLICT) void conflict() { }
}
