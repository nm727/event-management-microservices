package tn.fst.eventservice.entities;

import javax.persistence.*;
import java.time.LocalDate;

@Entity
@Table(name = "events")
public class Event {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long idEvent;

    @Column(nullable = false, length = 255)
    private String description;

    @Column(nullable = false)
    private LocalDate dateDebut;

    @Column(nullable = false)
    private LocalDate dateFin;

    @Column(nullable = false)
    private float cout = 0f;

    // External IDs only: both collection tables belong exclusively to the Event database.
    @com.fasterxml.jackson.annotation.JsonIgnore
    @ElementCollection
    @CollectionTable(name = "event_participants", joinColumns = @JoinColumn(name = "event_id"),
            uniqueConstraints = @UniqueConstraint(columnNames = {"event_id", "participant_id"}))
    @Column(name = "participant_id", nullable = false)
    private java.util.Set<Long> participantIds = new java.util.HashSet<>();

    @com.fasterxml.jackson.annotation.JsonIgnore
    @ElementCollection
    @CollectionTable(name = "event_logistics", joinColumns = @JoinColumn(name = "event_id"),
            uniqueConstraints = @UniqueConstraint(columnNames = {"event_id", "logistics_id"}))
    @Column(name = "logistics_id", nullable = false)
    private java.util.Set<Long> logisticsIds = new java.util.HashSet<>();

    public java.util.Set<Long> getParticipantIds() { return participantIds; }
    public java.util.Set<Long> getLogisticsIds() { return logisticsIds; }

    @com.fasterxml.jackson.annotation.JsonIgnore
    @Column(name = "cqrs_aggregate_id", unique = true, length = 36)
    private String cqrsAggregateId;
    public String getCqrsAggregateId() { return cqrsAggregateId; }
    public void setCqrsAggregateId(String id) { this.cqrsAggregateId = id; }
    protected Event() { }

    public Event(String description, LocalDate dateDebut, LocalDate dateFin) {
        this.description = description;
        this.dateDebut = dateDebut;
        this.dateFin = dateFin;
    }

    public Long getIdEvent() { return idEvent; }
    public String getDescription() { return description; }
    public LocalDate getDateDebut() { return dateDebut; }
    public LocalDate getDateFin() { return dateFin; }
    public float getCout() { return cout; }
    public void setDescription(String description) { this.description = description; }
    public void setDateDebut(LocalDate dateDebut) { this.dateDebut = dateDebut; }
    public void setDateFin(LocalDate dateFin) { this.dateFin = dateFin; }
    public void setCout(float cout) { this.cout = cout; }
}
