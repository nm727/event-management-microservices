package tn.fst.eventservice.services;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.eventservice.dto.EventRequest;
import tn.fst.eventservice.entities.Event;
import tn.fst.eventservice.repositories.EventRepository;
import java.time.LocalDate;
import java.util.List;

@Service
@Transactional
public class EventService {
    private final EventRepository repository;

    public EventService(EventRepository repository) { this.repository = repository; }

    public Event create(EventRequest request) {
        validateDates(request);
        Event event = new Event(request.getDescription().trim(), request.getDateDebut(), request.getDateFin());
        return repository.save(event);
    }

    @Transactional(readOnly = true)
    public List<Event> findAll() { return repository.findAll(); }

    @Transactional(readOnly = true)
    public Event findById(Long id) {
        return repository.findById(id).orElseThrow(() ->
                new ResponseStatusException(HttpStatus.NOT_FOUND, "Event not found: " + id));
    }

    public Event update(Long id, EventRequest request) {
        validateDates(request);
        Event event = findById(id);
        if (event.getCqrsAggregateId() != null) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Use CQRS command API for this event");
        }
        event.setDescription(request.getDescription().trim());
        event.setDateDebut(request.getDateDebut());
        event.setDateFin(request.getDateFin());
        return repository.save(event);
    }

    public void delete(Long id) {
        Event event = findById(id);
        if (event.getCqrsAggregateId() != null) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Use CQRS command API for this event");
        }
        repository.delete(event);
    }

    @Transactional(readOnly = true)
    public List<Event> between(LocalDate from, LocalDate to) {
        if (from.isAfter(to)) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid date range");
        }
        return repository.findByDateDebutBetweenOrderByDateDebutAsc(from, to);
    }

    private void validateDates(EventRequest request) {
        if (request.getDateDebut() != null && request.getDateFin() != null
                && request.getDateDebut().isAfter(request.getDateFin())) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                    "dateDebut must not be after dateFin");
        }
    }
}
