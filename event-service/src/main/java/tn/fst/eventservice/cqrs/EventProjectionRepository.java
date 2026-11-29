package tn.fst.eventservice.cqrs;

import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;

public interface EventProjectionRepository extends JpaRepository<EventProjectionState, String> {
    List<EventProjectionState> findByDeletedFalseOrderByEventIdAsc();
}