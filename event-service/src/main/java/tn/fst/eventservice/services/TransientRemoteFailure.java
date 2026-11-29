package tn.fst.eventservice.services;

import feign.FeignException;
import feign.RetryableException;
import java.util.function.Predicate;

// Retry only safe GET requests that failed transiently, never missing IDs or invalid JSON.
public class TransientRemoteFailure implements Predicate<Throwable> {
    @Override
    public boolean test(Throwable failure) {
        return failure instanceof RetryableException
                || (failure instanceof FeignException && ((FeignException) failure).status() >= 500);
    }
}