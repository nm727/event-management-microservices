package tn.fst.eventservice.cqrs;

import org.axonframework.commandhandling.gateway.CommandGateway;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import tn.fst.eventservice.dto.EventRequest;
import javax.validation.Valid;
import javax.validation.constraints.*;
import java.time.LocalDate;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.TimeUnit;

@RestController
@RequestMapping("/api/events/cqrs/commands")
public class EventCommandController {
    private final CommandGateway commands;
    public EventCommandController(CommandGateway commands) { this.commands = commands; }

    public record CreateRequest(@NotNull UUID aggregateId, @NotBlank @Size(max = 255) String description,
                                @NotNull LocalDate dateDebut, @NotNull LocalDate dateFin) { }

    @PostMapping
    public ResponseEntity<?> create(@Valid @RequestBody CreateRequest request) throws Exception {
        commands.send(new EventMessages.Create(request.aggregateId().toString(), request.description(),
                request.dateDebut(), request.dateFin())).get(10, TimeUnit.SECONDS);
        return accepted(request.aggregateId());
    }

    @PutMapping("/{id}")
    public ResponseEntity<?> update(@PathVariable UUID id, @Valid @RequestBody EventRequest request) throws Exception {
        commands.send(new EventMessages.Update(id.toString(), request.getDescription(),
                request.getDateDebut(), request.getDateFin())).get(10, TimeUnit.SECONDS);
        return accepted(id);
    }

    @DeleteMapping("/{id}")
    public ResponseEntity<?> delete(@PathVariable UUID id) throws Exception {
        commands.send(new EventMessages.Delete(id.toString())).get(10, TimeUnit.SECONDS);
        return accepted(id);
    }

    private ResponseEntity<?> accepted(UUID id) {
        return ResponseEntity.accepted().body(Map.of("aggregateId", id.toString(), "status", "accepted"));
    }
}