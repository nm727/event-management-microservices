package tn.fst.eventservice.cqrs;

import org.axonframework.modelling.command.TargetAggregateIdentifier;
import java.time.LocalDate;

// Message types are immutable and serialized into Axon Server, independently of JPA.
public final class EventMessages {
    private EventMessages() { }
    public record Create(@TargetAggregateIdentifier String aggregateId, String description,
                         LocalDate dateDebut, LocalDate dateFin) { }
    public record Update(@TargetAggregateIdentifier String aggregateId, String description,
                         LocalDate dateDebut, LocalDate dateFin) { }
    public record Delete(@TargetAggregateIdentifier String aggregateId) { }
    public record Created(String aggregateId, String description, LocalDate dateDebut,
                          LocalDate dateFin, float cout) { }
    public record Updated(String aggregateId, String description, LocalDate dateDebut,
                          LocalDate dateFin) { }
    public record Deleted(String aggregateId) { }
    public record ById(String aggregateId) { }
    public record All() { }
    // Typed envelope preserves list element types across the Axon/Jackson transport.
    public record Views(java.util.List<EventView> items) { }
}