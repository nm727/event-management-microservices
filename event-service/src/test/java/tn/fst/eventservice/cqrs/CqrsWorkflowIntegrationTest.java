package tn.fst.eventservice.cqrs;

import org.axonframework.commandhandling.gateway.CommandGateway;
import org.axonframework.queryhandling.QueryGateway;
import org.axonframework.eventsourcing.eventstore.EventStore;
import org.axonframework.eventhandling.GenericDomainEventMessage;
import org.axonframework.messaging.responsetypes.ResponseTypes;
import org.axonframework.serialization.Serializer;
import org.axonframework.serialization.SerializedObject;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.MockBean;
import org.springframework.http.MediaType;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import tn.fst.eventservice.clients.*;
import tn.fst.eventservice.dto.*;
import tn.fst.eventservice.repositories.EventRepository;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.*;
import java.util.concurrent.TimeUnit;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest(properties = {
        "spring.cloud.config.enabled=false",
        "spring.datasource.url=jdbc:h2:mem:cqrsworkflow;DB_CLOSE_DELAY=-1;DB_CLOSE_ON_EXIT=FALSE"
})
@AutoConfigureMockMvc
@ActiveProfiles("test")
class CqrsWorkflowIntegrationTest {
    @Autowired CommandGateway commands;
    @Autowired QueryGateway queries;
    @Autowired EventStore store;
    @Autowired EventProjection projection;
    @Autowired EventRepository events;
    @Autowired EventProjectionRepository states;
    @Autowired MockMvc mvc;
    @Autowired @Qualifier("eventSerializer") Serializer serializer;
    @Autowired @Qualifier("messageSerializer") Serializer messageSerializer;
    @MockBean ParticipantClient participants;
    @MockBean LogisticsClient logistics;
    private final LocalDate start = LocalDate.of(2027, 1, 15);
    private final LocalDate end = start.plusDays(1);

    private String create() {
        String id = UUID.randomUUID().toString();
        commands.sendAndWait(new EventMessages.Create(id, "CQRS", start, end));
        return id;
    }
    private EventView query(String id) throws Exception {
        return queries.query(new EventMessages.ById(id), EventView.class).get(5, TimeUnit.SECONDS);
    }

    @Test void commandEventProjectionQueryLifecycle() throws Exception {
        String id = create();
        EventView created = query(id);
        assertNotNull(created);
        assertTrue(created.idEvent() > 0);
        assertEquals("CQRS", created.description());
        assertEquals(0f, created.cout());
        commands.sendAndWait(new EventMessages.Update(id, "Updated", start, end.plusDays(1)));
        assertEquals("Updated", query(id).description());
        assertEquals(1, query(id).version());
        assertTrue(queries.query(new EventMessages.All(), EventMessages.Views.class)
                .get(5, TimeUnit.SECONDS).items().stream().anyMatch(v -> v.aggregateId().equals(id)));
        commands.sendAndWait(new EventMessages.Delete(id));
        assertNull(query(id));
        assertFalse(events.existsById(created.idEvent()));
        assertEquals(List.of("Created", "Updated", "Deleted"),
                store.readEvents(id).asStream().map(e -> e.getPayloadType().getSimpleName()).toList());
    }

    @Test void retryingCommandsPublishesNoDuplicateEventsOrRows() throws Exception {
        String id = create();
        long numericId = query(id).idEvent();
        commands.sendAndWait(new EventMessages.Create(id, "CQRS", start, end));
        commands.sendAndWait(new EventMessages.Update(id, "CQRS", start, end));
        assertEquals(1, store.readEvents(id).asStream().count());
        assertEquals(numericId, query(id).idEvent());
        commands.sendAndWait(new EventMessages.Delete(id));
        commands.sendAndWait(new EventMessages.Delete(id));
        assertEquals(2, store.readEvents(id).asStream().count());
    }

    @Test void redeliveryKeepsNumericIdAndTombstoneAndDoesNotResurrectDeletedEvent() throws Exception {
        String id = create();
        EventView initial = query(id);
        var created = new EventMessages.Created(id, "CQRS", start, end, 0f);
        projection.on(created, new GenericDomainEventMessage<>("EventAggregate", id, 0, created));
        assertEquals(initial.idEvent(), query(id).idEvent());
        commands.sendAndWait(new EventMessages.Update(id, "Updated", start, end));
        var updated = new EventMessages.Updated(id, "Updated", start, end);
        projection.on(updated, new GenericDomainEventMessage<>("EventAggregate", id, 1, updated));
        assertEquals(1, query(id).version());
        commands.sendAndWait(new EventMessages.Delete(id));
        projection.on(created, new GenericDomainEventMessage<>("EventAggregate", id, 0, created));
        projection.on(updated, new GenericDomainEventMessage<>("EventAggregate", id, 1, updated));
        var deleted = new EventMessages.Deleted(id);
        projection.on(deleted, new GenericDomainEventMessage<>("EventAggregate", id, 2, deleted));
        assertNull(query(id));
        assertTrue(states.findById(id).orElseThrow().isDeleted());
        assertFalse(events.existsById(initial.idEvent()));
    }

    @Test void cqrsEventsSupportFeignAssignmentsAndCommandDeletionCleansLocalLinksOnly() throws Exception {
        String id = create();
        long numericId = query(id).idEvent();
        when(participants.get(7L)).thenReturn(new ParticipantView(7L, "Test", "Test", "INVITE"));
        when(logistics.get(9L)).thenReturn(new LogisticsView(9L, "Item", true, new BigDecimal("120.50"), 2));
        mvc.perform(post("/api/events/" + numericId + "/participants/7")).andExpect(status().isOk());
        mvc.perform(post("/api/events/" + numericId + "/logistics/9")).andExpect(status().isOk());
        mvc.perform(get("/api/events/" + numericId + "/summary")).andExpect(status().isOk())
                .andExpect(jsonPath("$.reservedCost").value(241.00));
        commands.sendAndWait(new EventMessages.Update(id, "Updated", start, end));
        mvc.perform(get("/api/events/" + numericId + "/assignments"))
                .andExpect(jsonPath("$.participantIds[0]").value(7))
                .andExpect(jsonPath("$.logisticsIds[0]").value(9));
        // Direct writes would corrupt command-side truth; CQRS-created rows are command-owned.
        mvc.perform(delete("/api/events/" + numericId)).andExpect(status().isConflict());
        commands.sendAndWait(new EventMessages.Delete(id));
        mvc.perform(get("/api/events/" + numericId)).andExpect(status().isNotFound());
        verify(participants, times(2)).get(7L);
        verify(logistics, times(2)).get(9L);
        verifyNoMoreInteractions(participants, logistics);
    }

    @Test void restCommandAndQueryContractsAndInvalidCommand() throws Exception {
        String id = UUID.randomUUID().toString();
        mvc.perform(post("/api/events/cqrs/commands").contentType(MediaType.APPLICATION_JSON)
                .content("{\"aggregateId\":\"" + id + "\",\"description\":\"REST\",\"dateDebut\":\"2027-01-15\",\"dateFin\":\"2027-01-16\"}"))
                .andExpect(status().isAccepted()).andExpect(jsonPath("$.aggregateId").value(id));
        mvc.perform(get("/api/events/cqrs/queries/" + id)).andExpect(status().isOk())
                .andExpect(jsonPath("$.description").value("REST"));
        mvc.perform(get("/api/events/cqrs/queries/" + id + "/history"))
                .andExpect(jsonPath("$[0].type").value("Created"));
        mvc.perform(put("/api/events/cqrs/commands/" + id).contentType(MediaType.APPLICATION_JSON)
                .content("{\"description\":\"Invalid\",\"dateDebut\":\"2027-01-17\",\"dateFin\":\"2027-01-16\"}"))
                .andExpect(status().isBadRequest());
        assertEquals(1, store.readEvents(id).asStream().count());
        mvc.perform(delete("/api/events/cqrs/commands/" + id)).andExpect(status().isAccepted());
        mvc.perform(get("/api/events/cqrs/queries/" + id)).andExpect(status().isNotFound());
    }


    @Test void listQuerySurvivesJacksonTransportWithTypedElements() throws Exception {
        String id = create();
        try {
            EventMessages.Views source = queries.query(new EventMessages.All(), EventMessages.Views.class)
                    .get(5, TimeUnit.SECONDS);
            EventMessages.Views restored = messageSerializer.deserialize(messageSerializer.serialize(source, byte[].class));
            assertEquals(source, restored);
            assertTrue(restored.items().stream().anyMatch(v -> v.aggregateId().equals(id)));
            mvc.perform(get("/api/events/cqrs/queries")).andExpect(status().isOk())
                    .andExpect(jsonPath("$").isArray());
        } finally {
            commands.sendAndWait(new EventMessages.Delete(id));
        }
    }

    @Test void jacksonRoundTripsDomainEventsIncludingDates() {
        var value = new EventMessages.Created(UUID.randomUUID().toString(), "Serialized", start, end, 0f);
        SerializedObject<byte[]> serialized = serializer.serialize(value, byte[].class);
        assertEquals(value, serializer.deserialize(serialized));
    }
}