package com.creditintelligence.core;

import org.springframework.http.HttpStatus;
import org.springframework.http.ProblemDetail;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestControllerAdvice;

@RestControllerAdvice
class ApiErrors {
    @ExceptionHandler(BureauUnavailableException.class)
    @ResponseStatus(HttpStatus.SERVICE_UNAVAILABLE)
    ProblemDetail bureauUnavailable() { return problem(HttpStatus.SERVICE_UNAVAILABLE, "The credit bureau sandbox is unavailable."); }

    @ExceptionHandler(InvalidBureauRequestException.class)
    @ResponseStatus(HttpStatus.BAD_REQUEST)
    ProblemDetail invalidBureauRequest() { return problem(HttpStatus.BAD_REQUEST, "The bureau request is invalid."); }

    @ExceptionHandler({InvalidDocumentException.class, InvalidQueryException.class})
    @ResponseStatus(HttpStatus.BAD_REQUEST)
    ProblemDetail invalidRequest() { return problem(HttpStatus.BAD_REQUEST, "The request or document is invalid."); }

    @ExceptionHandler(UploadedDocumentMissingException.class)
    @ResponseStatus(HttpStatus.CONFLICT)
    ProblemDetail documentMissing() { return problem(HttpStatus.CONFLICT, "Upload the PDF before submitting the proposal."); }

    @ExceptionHandler(DocumentStorageUnavailableException.class)
    @ResponseStatus(HttpStatus.SERVICE_UNAVAILABLE)
    ProblemDetail documentStorageUnavailable() { return problem(HttpStatus.SERVICE_UNAVAILABLE, "Document storage is temporarily unavailable."); }

    @ExceptionHandler(ProposalNotVisibleException.class)
    @ResponseStatus(HttpStatus.NOT_FOUND)
    ProblemDetail proposalNotVisible() { return problem(HttpStatus.NOT_FOUND, "Proposal not found."); }

    @ExceptionHandler(IllegalArgumentException.class)
    @ResponseStatus(HttpStatus.BAD_REQUEST)
    ProblemDetail badRequest() { return problem(HttpStatus.BAD_REQUEST, "The request is invalid."); }

    @ExceptionHandler(IllegalStateException.class)
    @ResponseStatus(HttpStatus.CONFLICT)
    ProblemDetail conflict() { return problem(HttpStatus.CONFLICT, "The operation is not valid for the current proposal state."); }

    private static ProblemDetail problem(HttpStatus status, String detail) {
        return ProblemDetail.forStatusAndDetail(status, detail);
    }
}
