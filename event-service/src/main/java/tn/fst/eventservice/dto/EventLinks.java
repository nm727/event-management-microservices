package tn.fst.eventservice.dto;

import java.util.Set;

public record EventLinks(Long idEvent, Set<Long> participantIds, Set<Long> logisticsIds) { }