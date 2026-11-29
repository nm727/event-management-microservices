package tn.fst.logisticsservice.dto;

import javax.validation.constraints.*;
import java.math.BigDecimal;

public class LogisticsRequest {
    @NotBlank
    private String description;

    @NotNull
    private Boolean reserve;

    @NotNull
    @DecimalMin("0.00")
    @Digits(integer = 10, fraction = 2)
    private BigDecimal prixUnit;

    @NotNull
    @Min(0)
    private Integer quantite;

    public String getDescription() { return description; }
    public void setDescription(String description) { this.description = description; }
    public Boolean getReserve() { return reserve; }
    public void setReserve(Boolean reserve) { this.reserve = reserve; }
    public BigDecimal getPrixUnit() { return prixUnit; }
    public void setPrixUnit(BigDecimal prixUnit) { this.prixUnit = prixUnit; }
    public Integer getQuantite() { return quantite; }
    public void setQuantite(Integer quantite) { this.quantite = quantite; }
}
