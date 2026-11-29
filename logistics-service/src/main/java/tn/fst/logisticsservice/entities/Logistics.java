package tn.fst.logisticsservice.entities;

import javax.persistence.*;
import java.math.BigDecimal;

@Entity
@Table(name = "logistics")
public class Logistics {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long idLog;

    @Column(nullable = false)
    private String description;

    @Column(nullable = false)
    private boolean reserve;

    @Column(nullable = false, precision = 12, scale = 2)
    private BigDecimal prixUnit;

    @Column(nullable = false)
    private int quantite;

    protected Logistics() { }

    public Logistics(String description, boolean reserve, BigDecimal prixUnit, int quantite) {
        this.description = description;
        this.reserve = reserve;
        this.prixUnit = prixUnit;
        this.quantite = quantite;
    }

    public Long getIdLog() { return idLog; }
    public String getDescription() { return description; }
    public void setDescription(String description) { this.description = description; }
    public boolean isReserve() { return reserve; }
    public void setReserve(boolean reserve) { this.reserve = reserve; }
    public BigDecimal getPrixUnit() { return prixUnit; }
    public void setPrixUnit(BigDecimal prixUnit) { this.prixUnit = prixUnit; }
    public int getQuantite() { return quantite; }
    public void setQuantite(int quantite) { this.quantite = quantite; }
}
