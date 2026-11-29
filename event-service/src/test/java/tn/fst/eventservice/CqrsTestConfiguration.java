package tn.fst.eventservice;

import org.axonframework.eventsourcing.eventstore.EventStorageEngine;
import org.axonframework.eventsourcing.eventstore.inmemory.InMemoryEventStorageEngine;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Profile;

@Configuration
@Profile("test")
public class CqrsTestConfiguration {
    @Bean
    public EventStorageEngine testEventStorageEngine() { return new InMemoryEventStorageEngine(); }
}