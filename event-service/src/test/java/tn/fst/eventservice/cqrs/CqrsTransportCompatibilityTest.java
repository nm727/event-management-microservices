package tn.fst.eventservice.cqrs;

import io.grpc.ManagedChannel;
import io.grpc.ManagedChannelBuilder;
import io.grpc.Metadata;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;

class CqrsTransportCompatibilityTest {
    @Test
    void grpcRuntimeCanInitializeAlongsideEurekaDependencies() {
        // A lazy channel needs no server, but loads the real gRPC/Guava transport classes.
        ManagedChannel channel = ManagedChannelBuilder.forAddress("localhost", 8124).usePlaintext().build();
        try {
            Metadata metadata = new Metadata();
            Metadata.Key<String> key = Metadata.Key.of("axon-context", Metadata.ASCII_STRING_MARSHALLER);
            metadata.put(key, "default");
            assertEquals("default", metadata.get(key));
        } finally {
            channel.shutdownNow();
        }
    }
}
