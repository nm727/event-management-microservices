package tn.fst.eventservice.cqrs;

import org.axonframework.eventsourcing.eventstore.EventStore;
import org.axonframework.messaging.responsetypes.ResponseTypes;
import org.axonframework.queryhandling.QueryGateway;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;
import java.util.*;
import java.util.concurrent.TimeUnit;
import java.util.stream.Collectors;

@RestController
@RequestMapping("/api/events/cqrs/queries")
public class EventQueryController {
    private final QueryGateway queries;
    private final EventStore store;
    public EventQueryController(QueryGateway queries, EventStore store) {
        this.queries = queries;
        this.store = store;
    }

    @GetMapping("/{id}")
    public EventView byId(@PathVariable UUID id) throws Exception {
        EventView result = queries.query(new EventMessages.ById(id.toString()), EventView.class)
                .get(10, TimeUnit.SECONDS);
        if (result == null) throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Event projection not found");
        return result;
    }

    @GetMapping
    public List<EventView> all() throws Exception {
        return queries.query(new EventMessages.All(), ResponseTypes.multipleInstancesOf(EventView.class))
                .get(10, TimeUnit.SECONDS);
    }

    public record HistoryItem(long sequence, String type, String timestamp) { }

    // Read-only demonstration of committed domain events, independent of projection availability.
    @GetMapping("/{id}/history")
    public List<HistoryItem> history(@PathVariable UUID id) {
        return store.readEvents(id.toString()).asStream()
                .map(e -> new HistoryItem(e.getSequenceNumber(), e.getPayloadType().getSimpleName(),
                        e.getTimestamp().toString())).collect(Collectors.toList());
    }
}