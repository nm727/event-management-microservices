package tn.fst.participantservice.dto;

import tn.fst.participantservice.entities.Tache;
import javax.validation.constraints.NotBlank;
import javax.validation.constraints.NotNull;

public class ParticipantRequest {
    @NotBlank
    private String nom;
    @NotBlank
    private String prenom;
    @NotNull
    private Tache tache;

    public String getNom() { return nom; }
    public void setNom(String nom) { this.nom = nom; }
    public String getPrenom() { return prenom; }
    public void setPrenom(String prenom) { this.prenom = prenom; }
    public Tache getTache() { return tache; }
    public void setTache(Tache tache) { this.tache = tache; }
}
