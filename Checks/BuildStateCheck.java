package app.dockit.idea;

import java.nio.file.Files;
import java.nio.file.Path;

public class BuildStateCheck {
    static String check(BuildState s, String phase, int count) throws Exception {
        s.flush();
        String value = Files.readString(Path.of(System.getProperty("user.home"),
            "Library/Application Support/Dockit/IntelliJ", ProcessHandle.current().pid() + ".json"));
        if (!value.contains("\"phase\":\"" + phase + "\"") || !value.contains("\"count\":" + count))
            throw new AssertionError(value);
        return value.split("\"")[3];
    }
    public static void main(String[] args) throws Exception {
        var s = new BuildState();
        s.start();
        String first = check(s, "running", 1);
        s.start();
        check(s, "running", 2);
        s.finish(false, true);
        check(s, "running", 1);
        s.finish(false, false);
        if (!first.equals(check(s, "failed", 0))) throw new AssertionError("batch");
        s.start();
        s.finish(true, false);
        if (first.equals(check(s, "cancelled", 0))) throw new AssertionError("new batch");
        s.start();
        s.finish(false, false);
        check(s, "succeeded", 0);
        System.out.println("PASS IntelliJ build lifecycle");
    }
}
