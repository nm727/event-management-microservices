package tn.fst.eventservice.repositories;

import org.springframework.data.jpa.repository.JpaRepository;
import tn.fst.eventservice.entities.Event;
import java.time.LocalDate;
import java.util.List;

public interface EventRepository extends JpaRepository<Event, Long> {
    List<Event> findByDateDebutBetweenOrderByDateDebutAsc(LocalDate from, LocalDate to);
}
