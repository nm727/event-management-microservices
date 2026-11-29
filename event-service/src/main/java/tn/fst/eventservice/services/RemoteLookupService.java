package tn.fst.eventservice.services;

import feign.FeignException;
import io.github.resilience4j.circuitbreaker.CallNotPermittedException;
import io.github.resilience4j.circuitbreaker.CircuitBreaker;
import io.github.resilience4j.circuitbreaker.CircuitBreakerRegistry;
import io.github.resilience4j.ratelimiter.RateLimiter;
import io.github.resilience4j.ratelimiter.RateLimiterRegistry;
import io.github.resilience4j.ratelimiter.RequestNotPermitted;
import io.github.resilience4j.retry.Retry;
import io.github.resilience4j.retry.RetryRegistry;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.eventservice.clients.LogisticsClient;
import tn.fst.eventservice.clients.ParticipantClient;
import tn.fst.eventservice.dto.LogisticsView;
import tn.fst.eventservice.dto.ParticipantView;

import java.util.function.Supplier;

@Service
public class RemoteLookupService {
    private final ParticipantClient participants;
    private final LogisticsClient logistics;
    private final RetryRegistry retries;
    private final CircuitBreakerRegistry breakers;
    private final RateLimiterRegistry limiters;

    public RemoteLookupService(ParticipantClient participants, LogisticsClient logistics,
                               RetryRegistry retries, CircuitBreakerRegistry breakers,
                               RateLimiterRegistry limiters) {
        this.participants = participants;
        this.logistics = logistics;
        this.retries = retries;
        this.breakers = breakers;
        this.limiters = limiters;
    }

    public ParticipantView participant(Long id) {
        return lookup("participant", () -> {
            ParticipantView value = participants.get(id);
            if (value == null || !id.equals(value.idPart())) {
                throw new InvalidRemoteResponse();
            }
            return value;
        });
    }

    public LogisticsView logistics(Long id) {
        return lookup("logistics", () -> {
            LogisticsView value = logistics.get(id);
            if (value == null || !id.equals(value.idLog()) || value.reserve() == null
                    || value.prixUnit() == null || value.prixUnit().signum() < 0
                    || value.quantite() == null || value.quantite() < 0) {
                throw new InvalidRemoteResponse();
            }
            return value;
        });
    }

    private <T> T lookup(String name, Supplier<T> request) {
        // One rate-limit permit and one breaker outcome per logical lookup.
        // Only the inner safe GET is retried; fallback runs after all decorators.
        Supplier<T> retried = Retry.decorateSupplier(retries.retry(name), request);
        Supplier<T> guarded = CircuitBreaker.decorateSupplier(breakers.circuitBreaker(name), retried);
        Supplier<T> limited = RateLimiter.decorateSupplier(limiters.rateLimiter(name), guarded);
        try {
            return limited.get();
        } catch (RequestNotPermitted failure) {
            throw new ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS,
                    name + " lookup rate limit exceeded", failure);
        } catch (CallNotPermittedException failure) {
            throw unavailable(name, failure);
        } catch (FeignException failure) {
            if (failure.status() == 404) {
                throw new ResponseStatusException(HttpStatus.BAD_REQUEST,
                        name + " ID does not exist", failure);
            }
            if (new TransientRemoteFailure().test(failure)) {
                throw unavailable(name, failure);
            }
            throw new ResponseStatusException(HttpStatus.BAD_GATEWAY,
                    name + " returned an invalid response", failure);
        } catch (InvalidRemoteResponse failure) {
            throw new ResponseStatusException(HttpStatus.BAD_GATEWAY,
                    name + " returned incomplete or inconsistent data", failure);
        }
    }

    private ResponseStatusException unavailable(String name, RuntimeException failure) {
        return new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE,
                name + " service unavailable; retry later", failure);
    }

    private static class InvalidRemoteResponse extends RuntimeException { }
}