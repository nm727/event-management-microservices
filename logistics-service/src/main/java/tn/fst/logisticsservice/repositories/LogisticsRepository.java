package tn.fst.logisticsservice.repositories;

import org.springframework.data.jpa.repository.JpaRepository;
import tn.fst.logisticsservice.entities.Logistics;
import java.util.List;

public interface LogisticsRepository extends JpaRepository<Logistics, Long> {
    List<Logistics> findByReserve(boolean reserve);
}
