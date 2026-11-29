package tn.fst.participantservice.controllers;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.servlet.support.ServletUriComponentsBuilder;
import tn.fst.participantservice.dto.ParticipantRequest;
import tn.fst.participantservice.entities.Participant;
import tn.fst.participantservice.entities.Tache;
import tn.fst.participantservice.services.ParticipantService;
import javax.validation.Valid;
import java.net.URI;
import java.util.List;

@RestController
@RequestMapping("/api/participants")
public class ParticipantController {
    private final ParticipantService service;

    public ParticipantController(ParticipantService service) {
        this.service = service;
    }

    @PostMapping
    public ResponseEntity<Participant> create(@Valid @RequestBody ParticipantRequest request) {
        Participant created = service.create(request);
        URI location = ServletUriComponentsBuilder.fromCurrentRequest()
            .path("/{id}").buildAndExpand(created.getIdPart()).toUri();
        return ResponseEntity.created(location).body(created);
    }

    @GetMapping
    public List<Participant> all(@RequestParam(required = false) Tache tache) {
        return service.findAll(tache);
    }

    @GetMapping("/{id}")
    public Participant get(@PathVariable Long id) { return service.findById(id); }

    @PutMapping("/{id}")
    public Participant update(@PathVariable Long id, @Valid @RequestBody ParticipantRequest request) {
        return service.update(id, request);
    }

    @DeleteMapping("/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void delete(@PathVariable Long id) { service.delete(id); }
}
