package tn.fst.eventservice.clients;

import org.springframework.cloud.openfeign.FeignClient;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import tn.fst.eventservice.dto.ParticipantView;

@FeignClient(name = "participant-service")
public interface ParticipantClient {
    @GetMapping("/api/participants/{id}")
    ParticipantView get(@PathVariable("id") Long id);
}