package tn.fst.eventservice.cqrs;

import org.axonframework.modelling.command.AggregateNotFoundException;
import org.springframework.http.*;
import org.springframework.web.bind.annotation.*;
import java.util.Map;
import java.util.concurrent.*;

@RestControllerAdvice(assignableTypes = {EventCommandController.class, EventQueryController.class})
public class CqrsErrors {
    @ExceptionHandler(ExecutionException.class)
    public ResponseEntity<?> execution(ExecutionException failure) {
        Throwable cause = failure;
        while (cause != null) {
            if (cause instanceof org.axonframework.commandhandling.CommandExecutionException) {
                Object detail = ((org.axonframework.commandhandling.CommandExecutionException) cause).getDetails().orElse(null);
                if ("BAD_REQUEST".equals(detail) || "CONFLICT".equals(detail)) {
                    HttpStatus code = "BAD_REQUEST".equals(detail) ? HttpStatus.BAD_REQUEST : HttpStatus.CONFLICT;
                    return ResponseEntity.status(code).body(Map.of("error", code.getReasonPhrase()));
                }
            }
            if (cause.getCause() == null) break;
            cause = cause.getCause();
        }
        HttpStatus status = cause instanceof AggregateNotFoundException ? HttpStatus.NOT_FOUND
                : cause instanceof IllegalArgumentException ? HttpStatus.BAD_REQUEST
                : cause instanceof IllegalStateException ? HttpStatus.CONFLICT : HttpStatus.SERVICE_UNAVAILABLE;
        return ResponseEntity.status(status).body(Map.of("error", status.getReasonPhrase()));
    }

    @ExceptionHandler(TimeoutException.class)
    public ResponseEntity<?> timeout() {
        return ResponseEntity.status(HttpStatus.SERVICE_UNAVAILABLE)
                .body(Map.of("error", "Command/query timed out; poll the query before retrying the same command"));
    }
}