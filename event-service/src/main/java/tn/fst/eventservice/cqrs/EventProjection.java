package tn.fst.eventservice.cqrs;

import org.axonframework.config.ProcessingGroup;
import org.axonframework.eventhandling.DomainEventMessage;
import org.axonframework.eventhandling.EventHandler;
import org.axonframework.queryhandling.QueryHandler;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Transactional;
import tn.fst.eventservice.entities.Event;
import tn.fst.eventservice.repositories.EventRepository;
import java.util.stream.Collectors;

@Component
@ProcessingGroup("event-projection")
@Transactional
public class EventProjection {
    private final EventRepository events;
    private final EventProjectionRepository states;

    public EventProjection(EventRepository events, EventProjectionRepository states) {
        this.events = events;
        this.states = states;
    }

    @EventHandler
    public void on(EventMessages.Created event, DomainEventMessage<?> message) {
        if (states.existsById(event.aggregateId())) return;
        Event row = new Event(event.description(), event.dateDebut(), event.dateFin());
        row.setCqrsAggregateId(event.aggregateId());
        row.setCout(event.cout());
        events.saveAndFlush(row);
        states.save(new EventProjectionState(event.aggregateId(), row.getIdEvent(), message.getSequenceNumber()));
    }

    @EventHandler
    public void on(EventMessages.Updated event, DomainEventMessage<?> message) {
        EventProjectionState state = state(event.aggregateId());
        if (message.getSequenceNumber() <= state.getLastSequence()) return;
        requireNext(state, message.getSequenceNumber());
        Event row = events.findForAssignment(state.getEventId()).orElseThrow();
        row.setDescription(event.description());
        row.setDateDebut(event.dateDebut());
        row.setDateFin(event.dateFin());
        state.advance(message.getSequenceNumber(), false);
    }

    @EventHandler
    public void on(EventMessages.Deleted event, DomainEventMessage<?> message) {
        EventProjectionState state = state(event.aggregateId());
        if (message.getSequenceNumber() <= state.getLastSequence()) return;
        requireNext(state, message.getSequenceNumber());
        // JPA removes only local assignment collections. There are no remote DELETE calls.
        events.findForAssignment(state.getEventId()).ifPresent(events::delete);
        state.advance(message.getSequenceNumber(), true);
    }

    @QueryHandler
    @Transactional(readOnly = true)
    public EventView byId(EventMessages.ById query) {
        return states.findById(query.aggregateId()).filter(s -> !s.isDeleted())
                .flatMap(s -> events.findById(s.getEventId()).map(e -> EventView.from(s, e)))
                .orElse(null);
    }

    @QueryHandler
    @Transactional(readOnly = true)
    public EventMessages.Views all(EventMessages.All query) {
        return new EventMessages.Views(states.findByDeletedFalseOrderByEventIdAsc().stream()
                .map(s -> EventView.from(s, events.findById(s.getEventId()).orElseThrow()))
                .collect(Collectors.toList()));
    }

    private EventProjectionState state(String id) {
        return states.findById(id).orElseThrow(() -> new IllegalStateException("Missing create projection: " + id));
    }

    private void requireNext(EventProjectionState state, long sequence) {
        if (state.isDeleted() || sequence != state.getLastSequence() + 1) {
            throw new IllegalStateException("Out-of-order domain event");
        }
    }
}