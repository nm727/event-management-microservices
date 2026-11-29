package tn.fst.eventservice.clients;

import org.springframework.cloud.openfeign.FeignClient;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import tn.fst.eventservice.dto.LogisticsView;

@FeignClient(name = "logistics-service")
public interface LogisticsClient {
    @GetMapping("/api/logistics/{id}")
    LogisticsView get(@PathVariable("id") Long id);
}