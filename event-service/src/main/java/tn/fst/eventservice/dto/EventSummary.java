package tn.fst.eventservice.dto;

import java.math.BigDecimal;
import java.util.List;

public record EventSummary(Long idEvent, List<ParticipantView> participants,
                           List<LogisticsView> logistics, BigDecimal reservedCost) { }