package app.dockit.context;
final class Quote {
  static String json(String value){
    StringBuilder s=new StringBuilder("\"");
    for(int i=0;i<value.length();i++){
      char c=value.charAt(i);
      if(c=='\\'||c=='"')s.append('\\').append(c);
      else if(c<32||Character.isSurrogate(c))s.append(String.format("\\u%04x",(int)c));
      else s.append(c);
    }
    return s.append('"').toString();
  }
}
