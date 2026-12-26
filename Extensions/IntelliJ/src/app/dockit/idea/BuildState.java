package app.dockit.idea;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;

final class BuildState {
    private int running;
    private boolean failed, cancelled;
    private String batch;
    private long started;
    private CompletableFuture<Void> writes = CompletableFuture.completedFuture(null);

    void start() {
        if (running++ == 0) {
            started = System.currentTimeMillis();
            batch = UUID.randomUUID().toString();
            failed = cancelled = false;
        }
        publish();
    }

    void finish(boolean aborted, boolean errors) {
        if (running == 0) return;
        running--;
        failed |= errors && !aborted;
        cancelled |= aborted;
        publish();
    }

    private void publish() {
        String status = running > 0 ? "running" : failed ? "failed" : cancelled ? "cancelled" : "succeeded";
        String json = "{\"id\":\"" + batch + "\",\"phase\":\"" + status + "\",\"count\":" + running +
            ",\"started\":" + started + ",\"updated\":" + System.currentTimeMillis() + "}";
        // Never block the IDE event thread. Preserve start/finish order even on very short builds.
        writes = writes.handleAsync((ignored, previousError) -> {
            try {
                Path dir = Path.of(System.getProperty("user.home"), "Library/Application Support/Dockit/IntelliJ");
                Files.createDirectories(dir);
                Path target = dir.resolve(ProcessHandle.current().pid() + ".json");
                Path tmp = Files.createTempFile(dir, ".build-", ".tmp");
                try {
                    Files.writeString(tmp, json);
                    Files.move(tmp, target, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
                } finally {
                    Files.deleteIfExists(tmp);
                }
            } catch (IOException e) {
                System.err.println("Dockit could not update local build status");
            }
            return null;
        });
    }

    void flush() { writes.join(); }
}
