package tn.fst.participantservice.repositories;

import org.springframework.data.jpa.repository.JpaRepository;
import tn.fst.participantservice.entities.Participant;
import tn.fst.participantservice.entities.Tache;
import java.util.List;

public interface ParticipantRepository extends JpaRepository<Participant, Long> {
    List<Participant> findByTache(Tache tache);
}
