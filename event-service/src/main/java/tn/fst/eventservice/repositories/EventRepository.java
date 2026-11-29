package tn.fst.eventservice.repositories;

import org.springframework.data.jpa.repository.JpaRepository;
import tn.fst.eventservice.entities.Event;
import java.time.LocalDate;
import java.util.List;

public interface EventRepository extends JpaRepository<Event, Long> {
    @org.springframework.data.jpa.repository.Lock(javax.persistence.LockModeType.PESSIMISTIC_WRITE)
    @org.springframework.data.jpa.repository.Query("select e from Event e where e.idEvent = :id")
    java.util.Optional<Event> findForAssignment(@org.springframework.data.repository.query.Param("id") Long id);
    List<Event> findByDateDebutBetweenOrderByDateDebutAsc(LocalDate from, LocalDate to);
}
