package app.dockit.idea;

import com.intellij.task.ProjectTaskContext;
import com.intellij.task.ProjectTaskListener;
import com.intellij.task.ProjectTaskManager;
import java.util.IdentityHashMap;

// One listener per project, one aggregate for the IDE process.
public final class BuildListener implements ProjectTaskListener {
    private static final IdentityHashMap<ProjectTaskContext, Boolean> tasks = new IdentityHashMap<>();
    private static final BuildState state = new BuildState();

    @Override public void started(ProjectTaskContext context) {
        synchronized (tasks) {
            if (tasks.put(context, true) == null) state.start();
        }
    }
    @Override public void finished(ProjectTaskManager.Result result) {
        synchronized (tasks) {
            if (tasks.remove(result.getContext()) != null) state.finish(result.isAborted(), result.hasErrors());
        }
    }
}
