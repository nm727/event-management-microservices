package tn.fst.eventservice.cqrs;

import org.axonframework.commandhandling.CommandHandler;
import org.axonframework.eventsourcing.EventSourcingHandler;
import org.axonframework.modelling.command.AggregateIdentifier;
import org.axonframework.modelling.command.AggregateCreationPolicy;
import org.axonframework.modelling.command.CreationPolicy;
import org.axonframework.spring.stereotype.Aggregate;
import java.time.LocalDate;
import java.util.UUID;

import static org.axonframework.modelling.command.AggregateLifecycle.apply;

@Aggregate
public class EventAggregate {
    @AggregateIdentifier private String aggregateId;
    private String description;
    private LocalDate dateDebut;
    private LocalDate dateFin;
    private boolean deleted;

    protected EventAggregate() { }

    @CommandHandler
    @CreationPolicy(AggregateCreationPolicy.CREATE_IF_MISSING)
    public void create(EventMessages.Create command) {
        UUID.fromString(command.aggregateId());
        validate(command.description(), command.dateDebut(), command.dateFin());
        if (aggregateId != null) {
            if (!deleted && same(command.description(), command.dateDebut(), command.dateFin())) return;
            throw new org.axonframework.commandhandling.CommandExecutionException("Aggregate ID already used", null, "CONFLICT");
        }
        apply(new EventMessages.Created(command.aggregateId(), command.description().trim(),
                command.dateDebut(), command.dateFin(), 0f));
    }

    @CommandHandler
    public void update(EventMessages.Update command) {
        if (deleted) throw new org.axonframework.commandhandling.CommandExecutionException("Event has been deleted", null, "CONFLICT");
        validate(command.description(), command.dateDebut(), command.dateFin());
        if (same(command.description(), command.dateDebut(), command.dateFin())) return;
        apply(new EventMessages.Updated(aggregateId, command.description().trim(),
                command.dateDebut(), command.dateFin()));
    }

    @CommandHandler
    public void delete(EventMessages.Delete command) {
        // Retain a tombstone in the event-sourced aggregate: repeated DELETE is a safe no-op.
        if (!deleted) apply(new EventMessages.Deleted(aggregateId));
    }

    @EventSourcingHandler
    public void on(EventMessages.Created event) {
        aggregateId = event.aggregateId();
        description = event.description();
        dateDebut = event.dateDebut();
        dateFin = event.dateFin();
    }

    @EventSourcingHandler
    public void on(EventMessages.Updated event) {
        description = event.description();
        dateDebut = event.dateDebut();
        dateFin = event.dateFin();
    }

    @EventSourcingHandler
    public void on(EventMessages.Deleted event) { deleted = true; }

    private boolean same(String text, LocalDate start, LocalDate end) {
        return description.equals(text.trim()) && dateDebut.equals(start) && dateFin.equals(end);
    }

    private void validate(String text, LocalDate start, LocalDate end) {
        if (text == null || text.isBlank() || text.trim().length() > 255) {
            throw new org.axonframework.commandhandling.CommandExecutionException("Description must contain 1 to 255 characters", null, "BAD_REQUEST");
        }
        if (start == null || end == null || start.isAfter(end)) {
            throw new org.axonframework.commandhandling.CommandExecutionException("dateDebut must not be after dateFin; both dates are required", null, "BAD_REQUEST");
        }
    }
}