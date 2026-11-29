package tn.fst.eventservice.cqrs;

import org.axonframework.commandhandling.gateway.CommandGateway;
import org.axonframework.queryhandling.QueryGateway;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.test.context.ActiveProfiles;
import java.time.Duration;
import java.time.LocalDate;
import java.util.UUID;
import java.util.concurrent.TimeUnit;


import static org.junit.jupiter.api.Assertions.*;

@SpringBootTest(properties = {
        "spring.cloud.config.enabled=false",
        "spring.datasource.url=jdbc:h2:mem:cqrstracking;DB_CLOSE_DELAY=-1;DB_CLOSE_ON_EXIT=FALSE",
        "axon.eventhandling.processors.event-projection.mode=tracking"
})
@ActiveProfiles("test")
class CqrsTrackingIntegrationTest {
    @Autowired CommandGateway commands;
    @Autowired QueryGateway queries;

    private EventView query(String id) throws Exception {
        return queries.query(new EventMessages.ById(id), EventView.class).get(5, TimeUnit.SECONDS);
    }

    private void eventually(org.junit.jupiter.api.function.Executable assertion) throws Throwable {
        long deadline = System.nanoTime() + Duration.ofSeconds(15).toNanos();
        while (true) {
            try { assertion.execute(); return; }
            catch (AssertionError failure) {
                if (System.nanoTime() >= deadline) throw failure;
                Thread.sleep(50);
            }
        }
    }
    @Test void asynchronousTrackingProcessorMaintainsProjectionThroughEntireLifecycle() throws Throwable {
        String id = UUID.randomUUID().toString();
        LocalDate start = LocalDate.of(2027, 1, 15);
        commands.sendAndWait(new EventMessages.Create(id, "Tracking", start, start));
        eventually(() -> assertNotNull(query(id)));
        long numericId = query(id).idEvent();
        commands.sendAndWait(new EventMessages.Update(id, "Updated", start, start.plusDays(1)));
        eventually(() -> {
            assertEquals("Updated", query(id).description());
            assertEquals(numericId, query(id).idEvent());
            assertEquals(1, query(id).version());
        });
        commands.sendAndWait(new EventMessages.Delete(id));
        eventually(() -> assertNull(query(id)));
    }
}