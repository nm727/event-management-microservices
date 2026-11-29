package tn.fst.eventservice.services;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.eventservice.dto.EventLinks;
import tn.fst.eventservice.entities.Event;
import tn.fst.eventservice.repositories.EventRepository;

import java.util.Set;

@Service
public class EventLinkStore {
    private final EventRepository repository;

    public EventLinkStore(EventRepository repository) {
        this.repository = repository;
    }

    @Transactional(readOnly = true)
    public EventLinks links(Long eventId) {
        return snapshot(repository.findById(eventId).orElseThrow(() -> missing(eventId)));
    }

    @Transactional
    public EventLinks addParticipant(Long eventId, Long participantId) {
        Event event = repository.findForAssignment(eventId).orElseThrow(() -> missing(eventId));
        event.getParticipantIds().add(participantId);
        return snapshot(event);
    }

    @Transactional
    public EventLinks addLogistics(Long eventId, Long logisticsId) {
        Event event = repository.findForAssignment(eventId).orElseThrow(() -> missing(eventId));
        event.getLogisticsIds().add(logisticsId);
        return snapshot(event);
    }

    private EventLinks snapshot(Event event) {
        return new EventLinks(event.getIdEvent(), Set.copyOf(event.getParticipantIds()),
                Set.copyOf(event.getLogisticsIds()));
    }

    private ResponseStatusException missing(Long id) {
        return new ResponseStatusException(HttpStatus.NOT_FOUND, "Event not found: " + id);
    }
}