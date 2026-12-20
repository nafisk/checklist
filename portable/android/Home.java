package org.nafisk.checklist;

import android.app.*;
import android.content.*;
import android.os.Bundle;
import android.view.View;
import android.widget.*;
import org.json.*;
import java.io.*;
import java.nio.charset.StandardCharsets;

public final class Home extends Activity {
    private EditText input;
    private LinearLayout rows;
    private TextView heading;
    private Store list;
    private String exporting;

    @Override public void onSaveInstanceState(Bundle state) {
        state.putString("exporting",exporting);
        super.onSaveInstanceState(state);
    }

    private static byte[] serialize(Store current) throws JSONException {
        byte[] bytes = current.export().toString().getBytes(StandardCharsets.UTF_8);
        if(current.base!=null && !current.expired() && bytes.length>512000)
            throw new JSONException("Large draft");
        return bytes;
    }

    private Button action(String text, View.OnClickListener click) {
        Button button = new Button(this);
        button.setText(text);
        button.setOnClickListener(click);
        return button;
    }

    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        if (saved!=null) exporting = saved.getString("exporting");
        LinearLayout page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setPadding(36,54,36,24);
        heading = new TextView(this);
        heading.setTextSize(25);
        heading.setTextColor(0xff209aff);
        page.addView(heading);
        input = new EditText(this);
        input.setSingleLine();
        input.setHint("New task");
        page.addView(input);
        page.addView(action("Add task", v -> {
            String title = input.getText().toString().trim();
            if(title.isEmpty() || title.length()>500 || list==null) return;
            if (list.expired()) { render(); return; }
            try {
                list.rows.put(new JSONObject().put("title",title).put("done",false).put("time",""));
                list.save(this,list.token);
                input.setText("");
                render();
            } catch(JSONException e) { failed(); }
        }));
        ScrollView scroll = new ScrollView(this);
        rows = new LinearLayout(this);
        rows.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(rows);
        page.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));
        page.addView(action("Open Mac base",v -> startActivityForResult(
            new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
                .putExtra(Intent.EXTRA_MIME_TYPES,new String[]{"application/json","text/plain","application/octet-stream"}),1)));
        page.addView(action("Save file",v -> {
            try {
                if(list==null) return;
                serialize(list);
                exporting = list.token + ":" + list.expired();
                startActivityForResult(new Intent(Intent.ACTION_CREATE_DOCUMENT).setType("application/json")
                    .putExtra(Intent.EXTRA_TITLE,list.base==null || list.expired()?"tasks.json":"checklist-proposal.json"),2);
            } catch(JSONException e) { message("Make 1–250 changes to a current list before exporting."); }
        }));
        setContentView(page);
    }

    @Override protected void onResume() { super.onResume(); render(); }

    private void render() {
        rows.removeAllViews();
        try {
            list = Store.read(this);
            heading.setText((list.base==null?"Checklist":"Today · Mac copy")+"   "+list.date);
            input.setEnabled(!list.expired());
            if(list.expired()) heading.setText("Mac copy expired. Save a snapshot or open a fresh base.");
            for(int i=0;i<list.rows.length();i++) {
                final int index = i;
                JSONObject item = list.rows.getJSONObject(i);
                CheckBox box = new CheckBox(this);
                box.setTextSize(18);
                box.setEnabled(!list.expired());
                box.setText(item.getString("title")+"  "+item.getString("time"));
                box.setChecked(item.getBoolean("done"));
                box.setOnClickListener(v -> {
                    try { list.toggle(this,index); render(); } catch(JSONException e) { failed(); }
                });
                rows.addView(box);
            }
        } catch(JSONException e) { list=null; message("Cannot read the list."); }
    }

    private void message(String text) { Toast.makeText(this,text,Toast.LENGTH_LONG).show(); }
    private void failed() { message("List changed or unavailable. Try again."); render(); }

    @Override protected void onActivityResult(int request,int result,Intent data) {
        super.onActivityResult(request,result,data);
        if(result!=RESULT_OK || data==null || data.getData()==null) return;
        try {
            if(request==1) {
                byte[] bytes = new byte[4000001];
                int n=0, read;
                try(InputStream in=getContentResolver().openInputStream(data.getData())) {
                    while(n<bytes.length && (read=in.read(bytes,n,bytes.length-n))>0) n+=read;
                }
                if(n>=bytes.length) throw new IOException();
                Store next = Store.fresh(new JSONObject(new String(bytes,0,n,StandardCharsets.UTF_8)));
                String expected = Store.read(this).token;
                new AlertDialog.Builder(this).setTitle("Replace this device’s list?")
                    .setMessage("This replaces your local tasks with Today from the selected Mac file. Save any edits first.")
                    .setNegativeButton("Cancel",null).setPositiveButton("Replace",(d,i)->{
                        try { next.save(this,expected); render(); } catch(JSONException e) { failed(); }
                    }).show();
            } else if(request==2) {
                Store current = Store.read(this);
                if (!(current.token + ":" + current.expired()).equals(exporting)) {
                    message("List changed. File not saved. Discard the empty file and retry.");
                    return;
                }
                byte[] bytes = serialize(current);
                try(OutputStream out=getContentResolver().openOutputStream(data.getData(),"wt")) {
                    if (out==null) throw new IOException();
                    out.write(bytes);
                }
                exporting = null;
                message("File saved");
            }
        } catch(Exception e) { message(request==2 ? "Save failed. Check the file and try again." : "Check file access and use a current Mac base."); }
    }
}
