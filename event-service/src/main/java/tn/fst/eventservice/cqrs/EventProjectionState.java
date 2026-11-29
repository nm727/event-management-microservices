package tn.fst.eventservice.cqrs;

import javax.persistence.*;

// Durable UUID-to-numeric-ID mapping and per-aggregate replay checkpoint, including tombstones.
@Entity
@Table(name = "event_cqrs_projection")
public class EventProjectionState {
    @Id @Column(length = 36) private String aggregateId;
    @Column(nullable = false, unique = true) private Long eventId;
    @Column(nullable = false) private long lastSequence;
    @Column(nullable = false) private boolean deleted;
    protected EventProjectionState() { }
    public EventProjectionState(String aggregateId, Long eventId, long sequence) {
        this.aggregateId = aggregateId;
        this.eventId = eventId;
        this.lastSequence = sequence;
    }
    public String getAggregateId() { return aggregateId; }
    public Long getEventId() { return eventId; }
    public long getLastSequence() { return lastSequence; }
    public boolean isDeleted() { return deleted; }
    public void advance(long sequence, boolean deleted) {
        this.lastSequence = sequence;
        this.deleted = deleted;
    }
}