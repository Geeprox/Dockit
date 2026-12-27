package app.dockit.context;

import com.intellij.openapi.actionSystem.*;
import com.intellij.openapi.editor.*;
import com.intellij.openapi.fileEditor.FileDocumentManager;
import com.intellij.openapi.project.*;
import com.intellij.openapi.vfs.VirtualFile;
import java.awt.*;
import com.intellij.openapi.editor.event.*;
import com.intellij.openapi.Disposable;
import com.intellij.openapi.util.Disposer;
import java.io.IOException;
import java.nio.file.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.attribute.PosixFilePermissions;
import java.util.concurrent.*;
import javax.swing.*;
import java.util.Locale;

/** Only active after an explicit click in Tools. The current frame replaces the
 * previous frame. The optional local companion keeps the short history in RAM. */
public final class Capture extends ToggleAction implements DumbAware {
  private final String pid=Long.toString(ProcessHandle.current().pid());
  private final Path dir=Path.of(System.getProperty("user.home"),"Library","Application Support","Dockit","Context");
  private final Path target=dir.resolve("idea-"+pid+".json");
  private final ExecutorService disk=Executors.newSingleThreadExecutor(r->{
    Thread t=new Thread(r,"Dockit local snapshot");t.setDaemon(true);return t;
  });
  private final javax.swing.Timer timer=new javax.swing.Timer(1200,e->sample());
  private Disposable clicks;
  private int lastOffset=-1;
  private long activityAt;
  private final EditorMouseListener listener=new EditorMouseListener(){
    @Override public void mousePressed(EditorMouseEvent e){
      Editor ed=e.getEditor();
      if(!timer.isRunning()||ed.isDisposed()||ed.getEditorKind()!=EditorKind.MAIN_EDITOR||
        e.getArea()!=EditorMouseEventArea.EDITING_AREA)return;
      track(ed);
      clickLine=ed.xyToLogicalPosition(e.getMouseEvent().getPoint()).line+1;
      clickAt=activityAt=System.currentTimeMillis();
      SwingUtilities.invokeLater(()->{if(timer.isRunning()&&attached==ed)sample();});
    }
  };
  private Editor attached;
  private long clickAt;
  private int clickLine;
  private volatile long epoch;
  private volatile boolean writing;
  @Override public ActionUpdateThread getActionUpdateThread(){return ActionUpdateThread.EDT;}
  @Override public boolean isSelected(AnActionEvent e){return timer.isRunning();}
  @Override public void setSelected(AnActionEvent e,boolean on){
    epoch++;
    if(on){
      if(timer.isRunning())return;
      clicks=Disposer.newDisposable("Dockit local clicks");
      EditorFactory.getInstance().getEventMulticaster().addEditorMouseListener(listener,clicks);
      timer.start();sample();
    }
    else{
      stopCapture();
      disk.execute(()->{try{Files.deleteIfExists(target);}catch(IOException ignored){}});
    }
  }
  private void stopCapture(){
    timer.stop();track(null);
    if(clicks!=null){Disposer.dispose(clicks);clicks=null;}
  }
  private void track(Editor next){
    if(attached==next)return;
    lastOffset=-1;
    clickAt=0;clickLine=0;attached=next;

  }
  private static boolean source(String name){
    String ext=name.substring(name.lastIndexOf('.')+1).toLowerCase(Locale.ROOT);
    return name.contains(".") && java.util.Set.of("java","kt","kts","scala","go","py","js","ts","jsx","tsx","vue","rs","cpp","c","h","hpp","swift","php","xml","gradle","groovy","proto","sql","dart","rb","cs").contains(ext);
  }
  private void sample(){
    if(!timer.isRunning())return;
    long now=System.currentTimeMillis();
    StringBuilder projects=new StringBuilder();
    for(Project p:ProjectManager.getInstance().getOpenProjects()){
      if(p.isDisposed()||p.isDefault()||p.getBasePath()==null)continue;
      if(projects.length()>0)projects.append(',');
      projects.append(Quote.json(p.getBasePath()));
    }
    String view="null";
    Editor current=null;
    for(Editor ed:EditorFactory.getInstance().getAllEditors()){
      if(ed.isDisposed()||ed.getEditorKind()!=EditorKind.MAIN_EDITOR||!ed.getContentComponent().isFocusOwner())continue;
      Project p=ed.getProject();
      if(p==null||p.isDisposed()||p.getBasePath()==null)continue;
      VirtualFile f=FileDocumentManager.getInstance().getFile(ed.getDocument());
      if(f==null||!f.isInLocalFileSystem()||!source(f.getName())||!f.getPath().startsWith(p.getBasePath()+"/"))continue;
      Rectangle v=ed.getScrollingModel().getVisibleArea();
      if(v.height<1||v.width<1)continue;
      current=ed;track(current);
      int lines=Math.max(1,ed.getDocument().getLineCount());
      int first=Math.min(lines,ed.xyToLogicalPosition(new Point(v.x,v.y)).line+1);
      int last=Math.min(lines,ed.xyToLogicalPosition(new Point(v.x,v.y+v.height-1)).line+1);
      int offset=ed.getCaretModel().getOffset();
      if(lastOffset!=offset){activityAt=now;lastOffset=offset;}
      int caret=ed.getCaretModel().getLogicalPosition().line+1;
      view="{\"root\":"+Quote.json(p.getBasePath())+",\"file\":"+Quote.json(f.getPath().substring(p.getBasePath().length()+1))
        +",\"first\":"+first+",\"last\":"+last+",\"caret\":"+caret
        +",\"lines\":"+lines+",\"click\":"+Math.min(lines,clickLine)+",\"clickedAt\":"+clickAt+"}";
      break;
    }
    track(current);
    if(writing)return;
    long gen=epoch;
    String json="{\"at\":"+now+",\"activityAt\":"+activityAt+",\"pid\":"+pid+",\"open\":["+projects+"],\"view\":"+view+"}";
    writing=true;
    disk.execute(()->{
      Path tmp=null;
      try{
        if(gen!=epoch)return;
        Files.createDirectories(dir,PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rwx------")));
        if(Files.isSymbolicLink(dir))throw new IOException();
        tmp=Files.createTempFile(dir,".frame-",".tmp",PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rw-------")));
        Files.writeString(tmp,json,StandardCharsets.UTF_8);
        if(gen==epoch)Files.move(tmp,target,StandardCopyOption.ATOMIC_MOVE,StandardCopyOption.REPLACE_EXISTING);
        target.toFile().deleteOnExit();
      }catch(Exception failure){
        SwingUtilities.invokeLater(()->{if(gen==epoch){stopCapture();epoch++;}});
      }finally{
        if(tmp!=null)try{Files.deleteIfExists(tmp);}catch(IOException ignored){}
        writing=false;
      }
    });
  }
}
