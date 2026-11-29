package tn.fst.eventservice.dto;

import java.math.BigDecimal;

public record LogisticsView(Long idLog, String description, Boolean reserve,
                            BigDecimal prixUnit, Integer quantite) { }