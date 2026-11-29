package tn.fst.logisticsservice.services;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.logisticsservice.dto.LogisticsRequest;
import tn.fst.logisticsservice.entities.Logistics;
import tn.fst.logisticsservice.repositories.LogisticsRepository;
import java.util.List;

@Service
@Transactional
public class LogisticsService {
    private final LogisticsRepository repository;

    public LogisticsService(LogisticsRepository repository) { this.repository = repository; }

    public Logistics create(LogisticsRequest request) {
        return repository.save(new Logistics(request.getDescription().trim(), request.getReserve(),
            request.getPrixUnit(), request.getQuantite()));
    }

    @Transactional(readOnly = true)
    public List<Logistics> findAll(Boolean reserve) {
        return reserve == null ? repository.findAll() : repository.findByReserve(reserve);
    }

    @Transactional(readOnly = true)
    public Logistics findById(Long id) {
        return repository.findById(id).orElseThrow(() ->
            new ResponseStatusException(HttpStatus.NOT_FOUND, "Logistics not found: " + id));
    }

    public Logistics update(Long id, LogisticsRequest request) {
        Logistics item = findById(id);
        item.setDescription(request.getDescription().trim());
        item.setReserve(request.getReserve());
        item.setPrixUnit(request.getPrixUnit());
        item.setQuantite(request.getQuantite());
        return repository.save(item);
    }

    public void delete(Long id) { repository.delete(findById(id)); }
}
