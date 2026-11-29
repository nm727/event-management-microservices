package tn.fst.eventservice;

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

@SpringBootTest(properties = "spring.cloud.config.enabled=false")
@AutoConfigureMockMvc
@ActiveProfiles("test")
@Transactional
class EventControllerIntegrationTest {
    @Autowired MockMvc mvc;

    @Test
    void createReadUpdateDelete() throws Exception {
        String json = "{\"description\":\"Hackathon FST\",\"dateDebut\":\"2027-01-15\",\"dateFin\":\"2027-01-16\"}";
        String update = "{\"description\":\"Hackathon FST Updated\",\"dateDebut\":\"2027-01-15\",\"dateFin\":\"2027-01-17\"}";
        String location = mvc.perform(post("/api/events").contentType(MediaType.APPLICATION_JSON).content(json))
                .andExpect(status().isCreated()).andExpect(jsonPath("$.description").value("Hackathon FST"))
                .andReturn().getResponse().getHeader("Location");
        mvc.perform(get(location)).andExpect(status().isOk());
        mvc.perform(put(location).contentType(MediaType.APPLICATION_JSON).content(update))
                .andExpect(status().isOk()).andExpect(jsonPath("$.description").value("Hackathon FST Updated"));
        mvc.perform(delete(location)).andExpect(status().isNoContent());
        mvc.perform(get(location)).andExpect(status().isNotFound());
    }

    @Test
    void rejectInvalidDateRange() throws Exception {
        mvc.perform(post("/api/events").contentType(MediaType.APPLICATION_JSON)
                .content("{\"description\":\"Invalid\",\"dateDebut\":\"2027-01-17\",\"dateFin\":\"2027-01-15\"}"))
                .andExpect(status().isBadRequest());
    }

    @Test
    void rejectBlankDescription() throws Exception {
        mvc.perform(post("/api/events").contentType(MediaType.APPLICATION_JSON)
                .content("{\"description\":\"  \",\"dateDebut\":\"2027-01-15\",\"dateFin\":\"2027-01-16\"}"))
                .andExpect(status().isBadRequest());
    }
}
