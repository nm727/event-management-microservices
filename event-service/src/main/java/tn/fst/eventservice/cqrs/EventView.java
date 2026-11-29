package tn.fst.eventservice.cqrs;

import java.time.LocalDate;
import tn.fst.eventservice.entities.Event;

public record EventView(String aggregateId, Long idEvent, String description, LocalDate dateDebut,
                        LocalDate dateFin, float cout, long version) {
    public static EventView from(EventProjectionState state, Event event) {
        return new EventView(state.getAggregateId(), event.getIdEvent(), event.getDescription(),
                event.getDateDebut(), event.getDateFin(), event.getCout(), state.getLastSequence());
    }
}