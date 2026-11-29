package tn.fst.eventservice.controllers;

import org.springframework.web.bind.annotation.*;
import tn.fst.eventservice.dto.EventLinks;
import tn.fst.eventservice.dto.EventSummary;
import tn.fst.eventservice.services.EventAssignmentService;

@RestController
@RequestMapping("/api/events/{eventId}")
public class EventAssignmentController {
    private final EventAssignmentService service;

    public EventAssignmentController(EventAssignmentService service) {
        this.service = service;
    }

    @PostMapping("/participants/{participantId}")
    public EventLinks participant(@PathVariable Long eventId, @PathVariable Long participantId) {
        return service.assignParticipant(eventId, participantId);
    }

    @PostMapping("/logistics/{logisticsId}")
    public EventLinks logistics(@PathVariable Long eventId, @PathVariable Long logisticsId) {
        return service.assignLogistics(eventId, logisticsId);
    }

    @GetMapping("/assignments")
    public EventLinks assignments(@PathVariable Long eventId) {
        return service.links(eventId);
    }

    @GetMapping("/summary")
    public EventSummary summary(@PathVariable Long eventId) {
        return service.summary(eventId);
    }
}