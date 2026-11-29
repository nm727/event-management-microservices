package tn.fst.participantservice.services;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;
import tn.fst.participantservice.dto.ParticipantRequest;
import tn.fst.participantservice.entities.Participant;
import tn.fst.participantservice.entities.Tache;
import tn.fst.participantservice.repositories.ParticipantRepository;
import java.util.List;

@Service
@Transactional
public class ParticipantService {
    private final ParticipantRepository repository;

    public ParticipantService(ParticipantRepository repository) {
        this.repository = repository;
    }

    public Participant create(ParticipantRequest request) {
        return repository.save(new Participant(request.getNom().trim(), request.getPrenom().trim(), request.getTache()));
    }

    @Transactional(readOnly = true)
    public List<Participant> findAll(Tache tache) {
        return tache == null ? repository.findAll() : repository.findByTache(tache);
    }

    @Transactional(readOnly = true)
    public Participant findById(Long id) {
        return repository.findById(id).orElseThrow(() ->
            new ResponseStatusException(HttpStatus.NOT_FOUND, "Participant not found: " + id));
    }

    public Participant update(Long id, ParticipantRequest request) {
        Participant p = findById(id);
        p.setNom(request.getNom().trim());
        p.setPrenom(request.getPrenom().trim());
        p.setTache(request.getTache());
        return repository.save(p);
    }

    public void delete(Long id) {
        Participant p = findById(id);
        repository.delete(p);
    }
}
