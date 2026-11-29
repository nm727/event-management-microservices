package tn.fst.logisticsservice.controllers;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.servlet.support.ServletUriComponentsBuilder;
import tn.fst.logisticsservice.dto.LogisticsRequest;
import tn.fst.logisticsservice.entities.Logistics;
import tn.fst.logisticsservice.services.LogisticsService;
import javax.validation.Valid;
import java.net.URI;
import java.util.List;

@RestController
@RequestMapping("/api/logistics")
public class LogisticsController {
    private final LogisticsService service;

    public LogisticsController(LogisticsService service) { this.service = service; }

    @PostMapping
    public ResponseEntity<Logistics> create(@Valid @RequestBody LogisticsRequest request) {
        Logistics created = service.create(request);
        URI uri = ServletUriComponentsBuilder.fromCurrentRequest()
            .path("/{id}").buildAndExpand(created.getIdLog()).toUri();
        return ResponseEntity.created(uri).body(created);
    }

    @GetMapping
    public List<Logistics> all(@RequestParam(required = false) Boolean reserve) {
        return service.findAll(reserve);
    }

    @GetMapping("/{id}")
    public Logistics get(@PathVariable Long id) { return service.findById(id); }

    @PutMapping("/{id}")
    public Logistics update(@PathVariable Long id, @Valid @RequestBody LogisticsRequest request) {
        return service.update(id, request);
    }

    @DeleteMapping("/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void delete(@PathVariable Long id) { service.delete(id); }
}
