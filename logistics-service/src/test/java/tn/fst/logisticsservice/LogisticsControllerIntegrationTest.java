package tn.fst.logisticsservice;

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
class LogisticsControllerIntegrationTest {
    @Autowired MockMvc mvc;

    @Test
    void openApiDescribesCrudAndSwaggerLoads() throws Exception {
        mvc.perform(get("/v3/api-docs")).andExpect(status().isOk())
            .andExpect(jsonPath("$.paths['/api/logistics'].post").exists());
        mvc.perform(get("/swagger-ui/index.html")).andExpect(status().isOk());
    }

    @Test
    void createReadUpdateDelete() throws Exception {
        String original = "{\"description\":\"Projecteur\",\"reserve\":true,\"prixUnit\":120.50,\"quantite\":2}";
        String updated = "{\"description\":\"Projecteur HD\",\"reserve\":false,\"prixUnit\":130.00,\"quantite\":3}";
        String location = mvc.perform(post("/api/logistics")
            .contentType(MediaType.APPLICATION_JSON).content(original))
            .andExpect(status().isCreated())
            .andExpect(jsonPath("$.idLog").isNumber())
            .andExpect(jsonPath("$.reserve").value(true))
            .andReturn().getResponse().getHeader("Location");
        mvc.perform(get(location)).andExpect(status().isOk())
            .andExpect(jsonPath("$.description").value("Projecteur"));
        mvc.perform(put(location).contentType(MediaType.APPLICATION_JSON).content(updated))
            .andExpect(status().isOk()).andExpect(jsonPath("$.quantite").value(3));
        mvc.perform(get("/api/logistics?reserve=false"))
            .andExpect(status().isOk()).andExpect(jsonPath("$[0].reserve").value(false));
        mvc.perform(delete(location)).andExpect(status().isNoContent());
        mvc.perform(get(location)).andExpect(status().isNotFound());
    }

    @Test
    void rejectBlankDescription() throws Exception {
        mvc.perform(post("/api/logistics").contentType(MediaType.APPLICATION_JSON)
            .content("{\"description\":\"  \",\"reserve\":true,\"prixUnit\":10,\"quantite\":1}"))
            .andExpect(status().isBadRequest());
    }

    @Test
    void rejectNegativePrice() throws Exception {
        mvc.perform(post("/api/logistics").contentType(MediaType.APPLICATION_JSON)
            .content("{\"description\":\"Cables\",\"reserve\":true,\"prixUnit\":-1,\"quantite\":1}"))
            .andExpect(status().isBadRequest());
    }

    @Test
    void rejectNegativeQuantity() throws Exception {
        mvc.perform(post("/api/logistics").contentType(MediaType.APPLICATION_JSON)
            .content("{\"description\":\"Cables\",\"reserve\":true,\"prixUnit\":10,\"quantite\":-2}"))
            .andExpect(status().isBadRequest());
    }

    @Test
    void rejectMissingReservation() throws Exception {
        mvc.perform(post("/api/logistics").contentType(MediaType.APPLICATION_JSON)
            .content("{\"description\":\"Cables\",\"prixUnit\":10,\"quantite\":2}"))
            .andExpect(status().isBadRequest());
    }
}
