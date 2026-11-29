package tn.fst.eventservice.services;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.eventservice.dto.*;

import java.math.BigDecimal;
import java.util.List;
import java.util.stream.Collectors;

@Service
public class EventAssignmentService {
    private final EventLinkStore store;
    private final RemoteLookupService remote;

    public EventAssignmentService(EventLinkStore store, RemoteLookupService remote) {
        this.store = store;
        this.remote = remote;
    }

    public EventLinks assignParticipant(Long eventId, Long participantId) {
        positive(participantId);
        store.links(eventId); // Reject missing events before spending a remote call.
        remote.participant(participantId);
        return store.addParticipant(eventId, participantId);
    }

    public EventLinks assignLogistics(Long eventId, Long logisticsId) {
        positive(logisticsId);
        store.links(eventId);
        remote.logistics(logisticsId);
        return store.addLogistics(eventId, logisticsId);
    }

    public EventLinks links(Long eventId) {
        return store.links(eventId);
    }

    public EventSummary summary(Long eventId) {
        // Copy IDs within a short transaction, then release the DB connection before HTTP calls.
        EventLinks links = store.links(eventId);
        List<ParticipantView> participants = links.participantIds().stream().sorted()
                .map(remote::participant).collect(Collectors.toList());
        List<LogisticsView> logistics = links.logisticsIds().stream().sorted()
                .map(remote::logistics).collect(Collectors.toList());
        BigDecimal cost = logistics.stream().filter(LogisticsView::reserve)
                .map(item -> item.prixUnit().multiply(BigDecimal.valueOf(item.quantite())))
                .reduce(new BigDecimal("0.00"), BigDecimal::add);
        return new EventSummary(eventId, participants, logistics, cost);
    }

    private void positive(Long id) {
        if (id == null || id <= 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Assigned ID must be positive");
        }
    }
}