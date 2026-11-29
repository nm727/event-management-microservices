package tn.fst.eventservice.cqrs;

import org.axonframework.config.EventProcessingConfigurer;
import org.axonframework.eventhandling.PropagatingErrorHandler;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.context.annotation.Configuration;

@Configuration
public class CqrsConfiguration {
    @Autowired
    void projectionErrors(EventProcessingConfigurer processing) {
        // Do not silently skip a failed MySQL projection and advance its tracking token.
        processing.registerListenerInvocationErrorHandler("event-projection",
                configuration -> PropagatingErrorHandler.instance());
    }
}