package tn.fst.eventservice;

import feign.FeignException;
import io.github.resilience4j.circuitbreaker.CircuitBreakerRegistry;
import io.github.resilience4j.ratelimiter.RateLimiterRegistry;
import io.github.resilience4j.retry.RetryRegistry;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.mock.mockito.MockBean;
import org.springframework.http.HttpStatus;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.eventservice.clients.ParticipantClient;
import tn.fst.eventservice.clients.LogisticsClient;
import tn.fst.eventservice.dto.ParticipantView;
import tn.fst.eventservice.dto.LogisticsView;
import tn.fst.eventservice.services.RemoteLookupService;

import java.math.BigDecimal;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

// Unlike the HTTP business tests, this suite uses the actual application resilience settings.
// Only the transport is mocked, so delays, rate permits and fallback use real Resilience4j.
@SpringBootTest(properties = "spring.cloud.config.enabled=false")
@ActiveProfiles("test")
class ResilienceSettingsIntegrationTest {
    @Autowired RetryRegistry retries;
    @Autowired RateLimiterRegistry limiters;
    @Autowired CircuitBreakerRegistry breakers;
    @Autowired RemoteLookupService remote;
    @MockBean ParticipantClient participants;
    @MockBean LogisticsClient logistics;

    @BeforeEach
    void reset() {
        for (String name : new String[]{"participant", "logistics"}) {
            breakers.circuitBreaker(name).reset();
            limiters.remove(name);
        }
    }

    @Test
    void bothDependenciesUseTeacherSettings() {
        for (String name : new String[]{"participant", "logistics"}) {
            var retry = retries.retry(name).getRetryConfig();
            assertEquals(3, retry.getMaxAttempts());
            assertEquals(500L, retry.getIntervalBiFunction().apply(1, io.vavr.control.Either.left(new RuntimeException())).longValue());
            assertEquals(500L, retry.getIntervalBiFunction().apply(2, io.vavr.control.Either.left(new RuntimeException())).longValue());
            var rate = limiters.rateLimiter(name).getRateLimiterConfig();
            assertEquals(5, rate.getLimitForPeriod());
            assertEquals(Duration.ofSeconds(1), rate.getLimitRefreshPeriod());
            assertEquals(Duration.ZERO, rate.getTimeoutDuration());
        }
    }

    @Test
    void exhaustedRetryMakesThreeAttemptsWith500msGapsThenFallsBack() {
        List<Long> calls = new ArrayList<>();
        FeignException failure = mock(FeignException.class);
        when(failure.status()).thenReturn(503);
        when(participants.get(7L)).thenAnswer(invocation -> {
            calls.add(System.nanoTime());
            throw failure;
        });
        ResponseStatusException error = assertThrows(ResponseStatusException.class,
                () -> remote.participant(7L));
        assertEquals(HttpStatus.SERVICE_UNAVAILABLE, error.getStatus());
        verify(participants, times(3)).get(7L);
        for (int i = 1; i < calls.size(); i++) {
            assertTrue(calls.get(i) - calls.get(i - 1) >= Duration.ofMillis(500).toNanos(),
                    "Each retry must wait at least 500 ms");
        }
        assertEquals(1, breakers.circuitBreaker("participant").getMetrics().getNumberOfFailedCalls(),
                "Three attempts remain one logical circuit outcome");
    }

    @Test
    void fivePermitsRejectNextLookupIndependentlyAndRefillAfterOneSecond() throws Exception {
        when(participants.get(7L)).thenReturn(new ParticipantView(7L, "Test", "Test", "INVITE"));
        when(logistics.get(9L)).thenReturn(new LogisticsView(9L, "Test", true, BigDecimal.ONE, 1));
        var limiter = limiters.rateLimiter("participant");
        // Reserve the entire period atomically to avoid five HTTP calls straddling a refresh boundary.
        assertTrue(limiter.acquirePermission(5));
        ResponseStatusException error = assertThrows(ResponseStatusException.class,
                () -> remote.participant(7L));
        assertEquals(HttpStatus.TOO_MANY_REQUESTS, error.getStatus());
        verifyNoInteractions(participants);
        assertEquals(9L, remote.logistics(9L).idLog().longValue());
        assertEquals(0, breakers.circuitBreaker("participant").getMetrics().getNumberOfFailedCalls());
        Thread.sleep(1100);
        assertEquals(7L, remote.participant(7L).idPart().longValue());
        verify(participants, times(1)).get(7L);
    }
}