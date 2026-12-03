package tn.fst.eventservice;

import com.sun.net.httpserver.HttpServer;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.autoconfigure.actuate.metrics.AutoConfigureMetrics;
import org.springframework.boot.test.web.client.TestRestTemplate;
import org.springframework.http.*;
import org.springframework.test.context.*;
import tn.fst.eventservice.clients.LogisticsClient;
import static org.junit.jupiter.api.Assertions.*;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT, properties = {
    "spring.cloud.config.enabled=false", "spring.zipkin.enabled=false",
    "spring.sleuth.sampler.probability=1.0", "spring.cloud.loadbalancer.cache.enabled=false"
})
@ActiveProfiles("test")
@AutoConfigureMetrics
class ObservabilityIntegrationTest {
    static final Set<Integer> reached = ConcurrentHashMap.newKeySet();
    static final AtomicReference<String> propagated = new AtomicReference<>();
    static final HttpServer first = server();
    static final HttpServer second = server();
    @Autowired TestRestTemplate http;
    @Autowired LogisticsClient logistics;

    static HttpServer server() {
        try {
            HttpServer s = HttpServer.create(new InetSocketAddress("localhost", 0), 0);
            s.createContext("/api/logistics/9", exchange -> {
                reached.add(s.getAddress().getPort());
                String trace = exchange.getRequestHeaders().getFirst("X-B3-TraceId");
                String single = exchange.getRequestHeaders().getFirst("b3");
                propagated.set(trace != null ? trace : single == null ? null : single.split("-")[0]);
                byte[] body = "{\"idLog\":9,\"description\":\"Demo\",\"reserve\":true,\"prixUnit\":120.50,\"quantite\":2}".getBytes(StandardCharsets.UTF_8);
                exchange.getResponseHeaders().set("Content-Type", "application/json");
                exchange.sendResponseHeaders(200, body.length);
                exchange.getResponseBody().write(body);
                exchange.close();
            });
            s.start();
            return s;
        } catch (Exception e) { throw new ExceptionInInitializerError(e); }
    }
    @DynamicPropertySource
    static void discovery(DynamicPropertyRegistry p) {
        p.add("spring.cloud.discovery.client.simple.instances.logistics-service[0].uri",
                () -> "http://localhost:" + first.getAddress().getPort());
        p.add("spring.cloud.discovery.client.simple.instances.logistics-service[1].uri",
                () -> "http://localhost:" + second.getAddress().getPort());
    }
    @AfterAll static void stop() { first.stop(0); second.stop(0); }

    @Test void openApiIncludesCrudAssignmentsAndCqrs() {
        var response = http.getForEntity("/v3/api-docs", com.fasterxml.jackson.databind.JsonNode.class);
        assertEquals(HttpStatus.OK, response.getStatusCode());
        var paths = response.getBody().get("paths");
        for (String path : new String[]{"/api/events", "/api/events/{eventId}/summary",
                "/api/events/cqrs/commands", "/api/events/cqrs/queries/{id}"}) {
            assertTrue(paths.has(path), "Missing OpenAPI path " + path);
        }
        assertEquals(HttpStatus.OK, http.getForEntity("/swagger-ui/index.html", String.class).getStatusCode());
    }

    @Test void actuatorExportsActualHttpJvmAndResilienceMetrics() throws Exception {
        assertEquals(HttpStatus.OK, http.getForEntity("/actuator/health", String.class).getStatusCode());
        assertEquals(HttpStatus.OK, http.getForEntity("/actuator/info", String.class).getStatusCode());
        http.getForEntity("/api/events", String.class);
        http.getForEntity("/api/events/9223372036854775807", String.class);
        String scrape = http.getForObject("/actuator/prometheus", String.class);
        assertNotNull(scrape);
        assertTrue(scrape.contains("application=\"event-service\""));
        assertTrue(scrape.contains("http_server_requests_seconds_count"));
        assertTrue(scrape.contains("status=\"404\""));
        assertTrue(scrape.contains("http_server_requests_seconds_bucket"));
        assertTrue(scrape.contains("jvm_memory_used_bytes"));
        assertTrue(scrape.contains("resilience4j_circuitbreaker_state"));
        assertTrue(scrape.contains("resilience4j_retry_calls_total"));
        assertTrue(scrape.contains("resilience4j_ratelimiter_available_permissions"));
        assertEquals(HttpStatus.NOT_FOUND, http.getForEntity("/actuator/env", String.class).getStatusCode());
        java.nio.file.Files.writeString(java.nio.file.Path.of("target/kan14-test-metrics.txt"), scrape);
    }

    @Test void inboundTraceContextReachesRealFeignHttpTransport() {
        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.APPLICATION_JSON);
        ResponseEntity<java.util.Map> created = http.postForEntity("/api/events",
            new HttpEntity<>("{\"description\":\"Trace test\",\"dateDebut\":\"2027-01-15\",\"dateFin\":\"2027-01-16\"}", headers), java.util.Map.class);
        String path = "/api/events/" + created.getBody().get("idEvent");
        try {
            String trace = "1234567890abcdef1234567890abcdef";
            headers.set("b3", trace + "-1234567890abcdef-1");
            propagated.set(null);
            assertEquals(HttpStatus.OK, http.exchange(path + "/logistics/9", HttpMethod.POST,
                new HttpEntity<>("", headers), String.class).getStatusCode());
            assertEquals(trace, propagated.get());
        } finally { http.delete(path); }
    }

    @Test void namedFeignClientDistributesActualRequestsAcrossTwoInstances() {
        reached.clear();
        for (int i = 0; i < 10; i++) assertEquals(9L, logistics.get(9L).idLog());
        assertEquals(Set.of(first.getAddress().getPort(), second.getAddress().getPort()), reached);
    }
}
