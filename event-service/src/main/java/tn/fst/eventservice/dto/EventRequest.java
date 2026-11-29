package tn.fst.eventservice.dto;

import com.fasterxml.jackson.annotation.JsonFormat;
import javax.validation.constraints.NotBlank;
import javax.validation.constraints.NotNull;
import javax.validation.constraints.Size;
import java.time.LocalDate;

public class EventRequest {
    @NotBlank @Size(max = 255)
    private String description;
    @NotNull @JsonFormat(pattern = "yyyy-MM-dd")
    private LocalDate dateDebut;
    @NotNull @JsonFormat(pattern = "yyyy-MM-dd")
    private LocalDate dateFin;

    public String getDescription() { return description; }
    public void setDescription(String description) { this.description = description; }
    public LocalDate getDateDebut() { return dateDebut; }
    public void setDateDebut(LocalDate dateDebut) { this.dateDebut = dateDebut; }
    public LocalDate getDateFin() { return dateFin; }
    public void setDateFin(LocalDate dateFin) { this.dateFin = dateFin; }
}
