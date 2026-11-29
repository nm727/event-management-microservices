package tn.fst.eventservice.cqrs;

import org.axonframework.test.aggregate.AggregateTestFixture;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import java.time.LocalDate;
import java.util.UUID;

class EventAggregateTest {
    private AggregateTestFixture<EventAggregate> fixture;
    private final String id = UUID.randomUUID().toString();
    private final LocalDate start = LocalDate.of(2027, 1, 15);
    private final LocalDate end = start.plusDays(1);
    private EventMessages.Created created() { return new EventMessages.Created(id, "Event", start, end, 0f); }
    @BeforeEach void setup() { fixture = new AggregateTestFixture<>(EventAggregate.class); }

    @Test void createsAndPublishes() {
        fixture.givenNoPriorActivity().when(new EventMessages.Create(id, " Event ", start, end))
                .expectSuccessfulHandlerExecution().expectEvents(created());
    }
    @Test void rejectsInvalidDates() {
        fixture.givenNoPriorActivity().when(new EventMessages.Create(id, "Event", end, start))
                .expectException(org.axonframework.commandhandling.CommandExecutionException.class).expectNoEvents();
    }
    @Test void rejectsBlankDescription() {
        fixture.givenNoPriorActivity().when(new EventMessages.Create(id, " ", start, end))
                .expectException(org.axonframework.commandhandling.CommandExecutionException.class).expectNoEvents();
    }
    @Test void updatesExistingAggregate() {
        fixture.given(created()).when(new EventMessages.Update(id, "Updated", start, end))
                .expectSuccessfulHandlerExecution().expectEvents(new EventMessages.Updated(id, "Updated", start, end));
    }
    @Test void deletesExistingAggregate() {
        fixture.given(created()).when(new EventMessages.Delete(id))
                .expectSuccessfulHandlerExecution().expectEvents(new EventMessages.Deleted(id));
    }
    @Test void duplicateCreateIsNoOp() {
        fixture.given(created()).when(new EventMessages.Create(id, "Event", start, end))
                .expectSuccessfulHandlerExecution().expectNoEvents();
    }
    @Test void conflictingCreateIsRejected() {
        fixture.given(created()).when(new EventMessages.Create(id, "Different", start, end))
                .expectException(org.axonframework.commandhandling.CommandExecutionException.class).expectNoEvents();
    }
    @Test void duplicateUpdateIsNoOp() {
        fixture.given(created()).when(new EventMessages.Update(id, "Event", start, end))
                .expectSuccessfulHandlerExecution().expectNoEvents();
    }
    @Test void duplicateDeleteIsNoOp() {
        fixture.given(created(), new EventMessages.Deleted(id)).when(new EventMessages.Delete(id))
                .expectSuccessfulHandlerExecution().expectNoEvents();
    }
    @Test void cannotUpdateDeletedAggregate() {
        fixture.given(created(), new EventMessages.Deleted(id)).when(new EventMessages.Update(id, "Updated", start, end))
                .expectException(org.axonframework.commandhandling.CommandExecutionException.class).expectNoEvents();
    }
    @Test void cannotUpdateUnknownAggregate() {
        fixture.givenNoPriorActivity().when(new EventMessages.Update(id, "Updated", start, end))
                .expectException(org.axonframework.modelling.command.AggregateNotFoundException.class).expectNoEvents();
    }
}