package tn.fst.logisticsservice.observability;
import java.io.IOException;
import javax.servlet.*;
import javax.servlet.http.*;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.context.annotation.Profile;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

// Local demonstration only; no payloads, customer IDs or query strings are logged.
@Component
@Profile("observability")
public class InstanceDiagnosticFilter extends OncePerRequestFilter {
    private static final Logger log = LoggerFactory.getLogger(InstanceDiagnosticFilter.class);
    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response,
                                    FilterChain chain) throws ServletException, IOException {
        if (request.getRequestURI().startsWith("/api/logistics")) {
            String instance = "logistics-service:" + request.getLocalPort();
            response.setHeader("X-Service-Instance", instance);
            log.info("Logistics request handled by {}", instance);
        }
        chain.doFilter(request, response);
    }
}
