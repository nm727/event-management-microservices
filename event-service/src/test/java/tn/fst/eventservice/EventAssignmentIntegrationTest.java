package tn.fst.eventservice;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.sun.net.httpserver.HttpServer;
import io.github.resilience4j.circuitbreaker.CircuitBreaker;
import io.github.resilience4j.circuitbreaker.CircuitBreakerRegistry;
import io.github.resilience4j.ratelimiter.RateLimiterRegistry;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.jdbc.core.JdbcTemplate;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.Executors;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.atomic.AtomicInteger;

import static org.junit.jupiter.api.Assertions.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest(properties = {
        "spring.cloud.config.enabled=false",
        "spring.cloud.loadbalancer.cache.enabled=false",
        "feign.client.config.default.readTimeout=1000",
        "resilience4j.retry.configs.default.waitDuration=1ms",
        "resilience4j.circuitbreaker.configs.default.waitDurationInOpenState=5s",
        "resilience4j.ratelimiter.configs.default.limitForPeriod=1000",
        "resilience4j.ratelimiter.configs.default.limitRefreshPeriod=1h"
})
@AutoConfigureMockMvc
@ActiveProfiles("test")
class EventAssignmentIntegrationTest {
    private static final AtomicInteger participantCalls = new AtomicInteger();
    private static final AtomicInteger logisticsCalls = new AtomicInteger();
    private static final AtomicInteger transientFailures = new AtomicInteger();
    private static volatile int participantStatus = 200;
    private static volatile int logisticsStatus = 200;
    private static volatile long delayMs;
    private static volatile String participantBody;
    private static volatile String logisticsBody;
    private static final ExecutorService executor = Executors.newCachedThreadPool();
    private static final HttpServer upstream = startServer();

    @Autowired MockMvc mvc;
    @Autowired ObjectMapper json;
    @Autowired CircuitBreakerRegistry breakers;
    @Autowired RateLimiterRegistry limiters;
    @Autowired JdbcTemplate jdbc;
    @Autowired org.springframework.cloud.client.discovery.simple.SimpleDiscoveryProperties discoveryProperties;
    private long eventId;

    // Exercise named Feign clients and Spring Cloud LoadBalancer, without an external Eureka process.
    @DynamicPropertySource
    static void discovery(DynamicPropertyRegistry properties) {
        String uri = "http://localhost:" + upstream.getAddress().getPort();
        properties.add("spring.cloud.discovery.client.simple.instances.participant-service[0].uri", () -> uri);
        properties.add("spring.cloud.discovery.client.simple.instances.logistics-service[0].uri", () -> uri);
    }

    private static HttpServer startServer() {
        try {
            HttpServer server = HttpServer.create(new InetSocketAddress("localhost", 0), 0);
            server.setExecutor(executor);
            server.createContext("/api/", exchange -> {
                boolean participant = exchange.getRequestURI().getPath().startsWith("/api/participants/");
                (participant ? participantCalls : logisticsCalls).incrementAndGet();
                int status = participant ? participantStatus : logisticsStatus;
                String body = participant ? participantBody : logisticsBody;
                if (participant && transientFailures.getAndUpdate(n -> Math.max(0, n - 1)) > 0) {
                    status = 503;
                    body = "{}";
                }
                long delay = delayMs;
                if (delay > 0) {
                    try { Thread.sleep(delay); }
                    catch (InterruptedException interrupted) { Thread.currentThread().interrupt(); }
                }
                try {
                    byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
                    exchange.getResponseHeaders().set("Content-Type", "application/json");
                    exchange.sendResponseHeaders(status, bytes.length);
                    exchange.getResponseBody().write(bytes);
                } catch (IOException ignored) {
                    // Timeout tests deliberately disconnect before the response.
                } finally {
                    exchange.close();
                }
            });
            server.start();
            return server;
        } catch (IOException failure) {
            throw new ExceptionInInitializerError(failure);
        }
    }

    @BeforeEach
    void reset() throws Exception {
        participantCalls.set(0);
        logisticsCalls.set(0);
        transientFailures.set(0);
        participantStatus = logisticsStatus = 200;
        delayMs = 0;
        participantBody = "{\"idPart\":7,\"nom\":\"Tounsi\",\"prenom\":\"Ahmed\",\"tache\":\"ORGANISATEUR\"}";
        logisticsBody = "{\"idLog\":9,\"description\":\"Projecteur\",\"reserve\":true,\"prixUnit\":120.50,\"quantite\":2}";
        for (String name : new String[]{"participant", "logistics"}) {
            breakers.circuitBreaker(name).reset();
            limiters.remove(name);
            limiters.rateLimiter(name);
        }
        String response = mvc.perform(post("/api/events").contentType(MediaType.APPLICATION_JSON)
                .content("{\"description\":\"KAN-12\",\"dateDebut\":\"2027-01-15\",\"dateFin\":\"2027-01-16\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        eventId = json.readTree(response).get("idEvent").asLong();
    }

    @AfterEach
    void cleanup() throws Exception {
        delayMs = 0;
        mvc.perform(delete("/api/events/" + eventId)).andExpect(status().isNoContent());
    }

    @AfterAll
    static void stopServer() {
        upstream.stop(0);
        executor.shutdownNow();
    }

    private String path(String suffix) { return "/api/events/" + eventId + suffix; }

    @Test
    void persistsUniqueAssignmentsCalculatesLiveCostAndPreservesCrud() throws Exception {
        mvc.perform(post(path("/participants/7"))).andExpect(status().isOk());
        mvc.perform(post(path("/participants/7"))).andExpect(status().isOk())
                .andExpect(jsonPath("$.participantIds.length()").value(1));
        mvc.perform(post(path("/logistics/9"))).andExpect(status().isOk());
        mvc.perform(post(path("/logistics/9"))).andExpect(status().isOk())
                .andExpect(jsonPath("$.logisticsIds.length()").value(1));
        assertEquals(1, jdbc.queryForObject("select count(*) from event_participants where event_id = ?", Integer.class, eventId));
        assertEquals(1, jdbc.queryForObject("select count(*) from event_logistics where event_id = ?", Integer.class, eventId));
        mvc.perform(get(path("/summary"))).andExpect(status().isOk())
                .andExpect(jsonPath("$.reservedCost").value(241.00))
                .andExpect(jsonPath("$.participants[0].idPart").value(7));
        logisticsBody = logisticsBody.replace("120.50", "150.25");
        mvc.perform(get(path("/summary"))).andExpect(status().isOk())
                .andExpect(jsonPath("$.reservedCost").value(300.50));
        logisticsBody = logisticsBody.replace("true", "false");
        mvc.perform(get(path("/summary"))).andExpect(status().isOk())
                .andExpect(jsonPath("$.reservedCost").value(0.00));
        mvc.perform(get("/api/events/" + eventId)).andExpect(status().isOk())
                .andExpect(jsonPath("$.participantIds").doesNotExist())
                .andExpect(jsonPath("$.logisticsIds").doesNotExist());
    }

    @Test
    void rejectsMissingEventAndNonPositiveIdsWithoutRemoteCalls() throws Exception {
        mvc.perform(post("/api/events/9223372036854775807/participants/7")).andExpect(status().isNotFound());
        mvc.perform(post(path("/participants/0"))).andExpect(status().isBadRequest());
        mvc.perform(post(path("/logistics/-1"))).andExpect(status().isBadRequest());
        assertEquals(0, participantCalls.get());
        assertEquals(0, logisticsCalls.get());
    }

    @Test
    void missingRemoteIdsAreNotRetriedOrCountedAsCircuitFailures() throws Exception {
        participantStatus = logisticsStatus = 404;
        for (int i = 0; i < 5; i++) {
            mvc.perform(post(path("/participants/7"))).andExpect(status().isBadRequest());
        }
        mvc.perform(post(path("/logistics/9"))).andExpect(status().isBadRequest());
        assertEquals(5, participantCalls.get());
        assertEquals(1, logisticsCalls.get());
        assertEquals(CircuitBreaker.State.CLOSED, breakers.circuitBreaker("participant").getState());
        assertEquals(0, breakers.circuitBreaker("participant").getMetrics().getNumberOfFailedCalls());
        mvc.perform(get(path("/assignments"))).andExpect(status().isOk())
                .andExpect(jsonPath("$.participantIds").isEmpty())
                .andExpect(jsonPath("$.logisticsIds").isEmpty());
    }

    @Test
    void retriesTransientFailureThenSucceeds() throws Exception {
        transientFailures.set(2);
        mvc.perform(post(path("/participants/7"))).andExpect(status().isOk());
        assertEquals(3, participantCalls.get());
    }

    @Test
    void opensCircuitFailsFastAndRecoversAfterWait() throws Exception {
        participantStatus = 503;
        for (int i = 0; i < 4; i++) {
            mvc.perform(post(path("/participants/7"))).andExpect(status().isServiceUnavailable());
        }
        assertEquals(12, participantCalls.get());
        assertEquals(CircuitBreaker.State.OPEN, breakers.circuitBreaker("participant").getState());
        mvc.perform(post(path("/participants/7"))).andExpect(status().isServiceUnavailable());
        assertEquals(12, participantCalls.get());
        mvc.perform(get(path("/assignments"))).andExpect(jsonPath("$.participantIds").isEmpty());
        // Failure of Participant must not open the independent Logistics circuit.
        mvc.perform(post(path("/logistics/9"))).andExpect(status().isOk());
        participantStatus = 200;
        Thread.sleep(5100);
        mvc.perform(post(path("/participants/7"))).andExpect(status().isOk());
        mvc.perform(post(path("/participants/7"))).andExpect(status().isOk());
        assertEquals(CircuitBreaker.State.CLOSED, breakers.circuitBreaker("participant").getState());
    }

    @Test
    void rateLimitDoesNotCallUpstreamOrRetryOrDamageCircuit() throws Exception {
        var limiter = limiters.rateLimiter("participant");
        while (limiter.acquirePermission()) { /* exhaust the fixed test period */ }
        mvc.perform(post(path("/participants/7"))).andExpect(status().isTooManyRequests());
        assertEquals(0, participantCalls.get());
        assertEquals(0, breakers.circuitBreaker("participant").getMetrics().getNumberOfFailedCalls());
        limiters.remove("participant");
        mvc.perform(post(path("/participants/7"))).andExpect(status().isOk());
    }

    @Test
    void malformedAndInconsistentLogisticsNeverProduceAssignments() throws Exception {
        logisticsBody = "{broken";
        mvc.perform(post(path("/logistics/9"))).andExpect(status().isBadGateway());
        assertEquals(1, logisticsCalls.get());
        logisticsBody = "{\"idLog\":9,\"reserve\":true}";
        mvc.perform(post(path("/logistics/9"))).andExpect(status().isBadGateway());
        logisticsBody = "{\"idLog\":99,\"reserve\":true,\"prixUnit\":10,\"quantite\":2}";
        mvc.perform(post(path("/logistics/9"))).andExpect(status().isBadGateway());
        mvc.perform(get(path("/assignments"))).andExpect(jsonPath("$.logisticsIds").isEmpty());
    }

    @Test
    void slowUpstreamTimesOutWithBoundedRetries() throws Exception {
        delayMs = 6000; // Upstream response exceeds five seconds.
        long started = System.nanoTime();
        mvc.perform(post(path("/participants/7"))).andExpect(status().isServiceUnavailable());
        assertEquals(3, participantCalls.get());
        assertTrue(java.time.Duration.ofNanos(System.nanoTime() - started).toMillis() < 5500);
        mvc.perform(get(path("/assignments"))).andExpect(jsonPath("$.participantIds").isEmpty());
    }


    @Test
    void incorrectDiscoveryAddressFailsWithoutAssignmentThenRecovers() throws Exception {
        var instance = discoveryProperties.getInstances().get("participant-service").get(0);
        var original = instance.getUri();
        try (java.net.ServerSocket invalidEndpoint = new java.net.ServerSocket(0)) {
            instance.setUri(java.net.URI.create("http://localhost:" + invalidEndpoint.getLocalPort()));
            mvc.perform(post(path("/participants/7"))).andExpect(status().isServiceUnavailable());
            assertEquals(0, participantCalls.get());
            mvc.perform(get(path("/assignments"))).andExpect(jsonPath("$.participantIds").isEmpty());
        } finally {
            instance.setUri(original);
        }
        mvc.perform(post(path("/participants/7"))).andExpect(status().isOk());
        assertEquals(1, participantCalls.get());
    }

    @Test
    void unavailableLogisticsDoesNotReturnAFakeZeroCost() throws Exception {
        mvc.perform(post(path("/logistics/9"))).andExpect(status().isOk());
        logisticsStatus = 500; // e.g. the remote service cannot reach its database
        mvc.perform(get(path("/summary"))).andExpect(status().isServiceUnavailable());
        assertEquals(4, logisticsCalls.get()); // initial assignment + three read attempts
        mvc.perform(get(path("/assignments"))).andExpect(status().isOk())
                .andExpect(jsonPath("$.logisticsIds[0]").value(9));
        logisticsStatus = 200;
        mvc.perform(get(path("/summary"))).andExpect(status().isOk())
                .andExpect(jsonPath("$.reservedCost").value(241.00));
    }

    @Test
    void deletionCleansUpOnlyEventOwnedLinks() throws Exception {
        mvc.perform(post(path("/participants/7"))).andExpect(status().isOk());
        mvc.perform(post(path("/logistics/9"))).andExpect(status().isOk());
        mvc.perform(delete("/api/events/" + eventId)).andExpect(status().isNoContent());
        assertEquals(0, jdbc.queryForObject("select count(*) from event_participants where event_id = ?", Integer.class, eventId));
        assertEquals(0, jdbc.queryForObject("select count(*) from event_logistics where event_id = ?", Integer.class, eventId));
        assertEquals(1, participantCalls.get());
        assertEquals(1, logisticsCalls.get());
        // Create a fresh Event for the common cleanup.
        String response = mvc.perform(post("/api/events").contentType(MediaType.APPLICATION_JSON)
                .content("{\"description\":\"cleanup\",\"dateDebut\":\"2027-01-15\",\"dateFin\":\"2027-01-16\"}"))
                .andExpect(status().isCreated()).andReturn().getResponse().getContentAsString();
        eventId = json.readTree(response).get("idEvent").asLong();
    }
}
