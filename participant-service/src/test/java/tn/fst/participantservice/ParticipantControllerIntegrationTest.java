package tn.fst.participantservice;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.context.ActiveProfiles;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
@ActiveProfiles("test")
@Transactional
class ParticipantControllerIntegrationTest {
    @Autowired MockMvc mvc;

    @Test
    void openApiDescribesCrudAndSwaggerLoads() throws Exception {
        mvc.perform(get("/v3/api-docs")).andExpect(status().isOk())
            .andExpect(jsonPath("$.paths['/api/participants'].post").exists());
        mvc.perform(get("/swagger-ui/index.html")).andExpect(status().isOk());
    }

    @Test
    void createReadUpdateDelete() throws Exception {
        String input = "{\"nom\":\"Tounsi\",\"prenom\":\"Ahmed\",\"tache\":\"ORGANISATEUR\"}";
        String updated = "{\"nom\":\"Tounsi\",\"prenom\":\"Amine\",\"tache\":\"ANIMATEUR\"}";
        String location = mvc.perform(post("/api/participants").contentType(MediaType.APPLICATION_JSON).content(input))
            .andExpect(status().isCreated())
            .andExpect(jsonPath("$.idPart").isNumber())
            .andExpect(jsonPath("$.tache").value("ORGANISATEUR"))
            .andReturn().getResponse().getHeader("Location");
        mvc.perform(get(location)).andExpect(status().isOk()).andExpect(jsonPath("$.prenom").value("Ahmed"));
        mvc.perform(put(location).contentType(MediaType.APPLICATION_JSON).content(updated))
            .andExpect(status().isOk()).andExpect(jsonPath("$.tache").value("ANIMATEUR"));
        mvc.perform(get("/api/participants?tache=ANIMATEUR")).andExpect(status().isOk())
            .andExpect(jsonPath("$[0].prenom").value("Amine"));
        mvc.perform(delete(location)).andExpect(status().isNoContent());
        mvc.perform(get(location)).andExpect(status().isNotFound());
    }

    
    @Test
    void rejectBlankName() throws Exception {
        mvc.perform(post("/api/participants")
                .contentType(MediaType.APPLICATION_JSON)
                .content("{\"nom\":\"  \",\"prenom\":\"Ahmed\",\"tache\":\"INVITE\"}"))
            .andExpect(status().isBadRequest());
    }


    @Test
    void rejectMissingRole() throws Exception {
        mvc.perform(post("/api/participants").contentType(MediaType.APPLICATION_JSON)
            .content("{\"nom\":\"Tounsi\",\"prenom\":\"Ahmed\"}"))
            .andExpect(status().isBadRequest());
    }

    @Test
    void rejectInvalidRole() throws Exception {
        mvc.perform(post("/api/participants").contentType(MediaType.APPLICATION_JSON)
            .content("{\"nom\":\"Tounsi\",\"prenom\":\"Ahmed\",\"tache\":\"UNKNOWN\"}"))
            .andExpect(status().isBadRequest());
    }
}
