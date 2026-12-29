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
    private Button start, end;
    private final String[] times = {"", ""};

    private void chooseTime(int index) {
        String value = times[index];
        java.time.LocalTime initial = value.isEmpty() ? java.time.LocalTime.now(java.time.ZoneId.of("America/New_York"))
            : java.time.LocalTime.parse(value);
        if (index == 1 && value.isEmpty() && !times[0].isEmpty())
            initial = java.time.LocalTime.parse(times[0]).plusMinutes(15);
        TimePickerDialog picker = new TimePickerDialog(this, (view,h,m) -> {
            times[index] = String.format(java.util.Locale.US,"%02d:%02d",h,m);
            showTimes();
        }, initial.getHour(),initial.getMinute(),false);
        picker.setButton(DialogInterface.BUTTON_NEUTRAL,"Clear",(dialog,which)->{ times[index]=""; showTimes(); });
        picker.show();
    }

    private void schedule(Store current, int index) {
        java.time.LocalTime now = java.time.LocalTime.now(java.time.ZoneId.of("America/New_York"));
        TimePickerDialog picker = new TimePickerDialog(this, (view,h,m) -> {
            try {
                current.schedule(this,index,String.format(java.util.Locale.US,"%02d:%02d",h,m));
                render();
            } catch(JSONException e) { failed(); }
        }, now.getHour(),now.getMinute(),false);
        picker.setTitle("Start · ET");
        picker.show();
    }

    private void showTimes() {
        start.setText(times[0].isEmpty() ? "Start · ET" : "Start " + Appearance.clock(times[0]));
        end.setText(times[1].isEmpty() ? "End · ET" : "End " + Appearance.clock(times[1]));
    }

    private void addEntry(boolean pause) {
        if(list == null || list.expired()) return;
        String title = input.getText().toString().trim();
        if (pause && title.isEmpty()) title="Break";
        if (!Store.validTitle(title)) { message("Use one line of up to 500 characters."); return; }
        if (times[0].isEmpty() && (pause || !times[1].isEmpty())) { message("Choose a start time."); return; }
        if (pause && times[1].isEmpty()) { message("Choose an end time for the break."); return; }
        if (!times[1].isEmpty() && times[1].compareTo(times[0])<=0) { message("End must be after start."); return; }
        String time = times[1].isEmpty() ? times[0] : times[0]+"-"+times[1];
        try {
            JSONObject row=new JSONObject().put("title",title).put("done",false).put("time",time);
            if(pause) row.put("kind","break");
            list.rows.put(row);
            list.save(this,list.token);
            input.setText("");
            times[0]=times[1]="";
            showTimes();
            render();
        } catch(JSONException e) { failed(); }
    }
    private Palette palette;
    private Button theme,zone;
    private LinearLayout page;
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
        page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setPadding(36,54,36,24);
        heading = new TextView(this);
        heading.setTextSize(25);
        heading.setTextColor(0xff209aff);
        page.addView(heading);
        SharedPreferences prefs=getSharedPreferences("appearance",0);
        LinearLayout settings=new LinearLayout(this);
        theme=action("Theme", v -> new AlertDialog.Builder(this).setTitle("Theme")
            .setSingleChoiceItems(Appearance.themes,Appearance.choice(this),(dialog,i)->{
                prefs.edit().putInt("theme",i).apply();
                dialog.dismiss();render();TodayWidget.refresh(this);
            }).show());
        zone=action("Events", v -> {
            prefs.edit().putBoolean("local",!prefs.getBoolean("local",false)).apply();
            render();TodayWidget.refresh(this);
        });
        settings.addView(theme,new LinearLayout.LayoutParams(0,-2,1));
        settings.addView(zone,new LinearLayout.LayoutParams(0,-2,1));
        page.addView(settings);
        input = new EditText(this);
        input.setSingleLine();
        input.setHint("Task or optional break name");
        page.addView(input);
        LinearLayout range = new LinearLayout(this), actions = new LinearLayout(this);
        start = action("",v->chooseTime(0));
        end = action("",v->chooseTime(1));
        showTimes();
        range.addView(start,new LinearLayout.LayoutParams(0,-2,1));
        range.addView(end,new LinearLayout.LayoutParams(0,-2,1));
        actions.addView(action("Add task",v->addEntry(false)),new LinearLayout.LayoutParams(0,-2,1));
        actions.addView(action("Add break",v->addEntry(true)),new LinearLayout.LayoutParams(0,-2,1));
        page.addView(range);
        page.addView(actions);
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

    @Override protected void onResume() {
        super.onResume();
        render();
        Intent intent=getIntent();
        if (list==null || !list.token.equals(intent.getStringExtra("schedule"))) return;
        intent.removeExtra("schedule");
        int index=intent.getIntExtra("row",-1);
        try {
            if (index>=0 && index<list.rows.length() && list.canSchedule(index)) schedule(list,index);
        } catch(JSONException e) { failed(); }
    }

    private void colorActions(LinearLayout group) {
        for(int i=0;i<group.getChildCount();i++){
            View child=group.getChildAt(i);
            if(child instanceof LinearLayout)colorActions((LinearLayout)child);
            if(child instanceof Button){
                Button button=(Button)child;
                button.setTextColor(palette.accent);
                button.setAllCaps(false);
                button.setBackgroundTintList(android.content.res.ColorStateList.valueOf(palette.panel));
            }
        }
    }

    private void render() {
        palette=Appearance.palette(this);
        page.setBackgroundColor(palette.background);
        heading.setTextColor(palette.accent);
        input.setTextColor(palette.ink);input.setHintTextColor(palette.muted);
        input.setBackgroundTintList(android.content.res.ColorStateList.valueOf(palette.line));
        SharedPreferences prefs=getSharedPreferences("appearance",0);
        theme.setText("Theme · "+Appearance.themes[Appearance.choice(this)]);
        zone.setText(prefs.getBoolean("local",false)?"Events · Device":"Events · ET");
        colorActions(page);
        rows.removeAllViews();
        try {
            list = Store.read(this);
            heading.setText((list.base==null?"Checklist":"Today · Mac copy")+"   "+list.date);
            input.setEnabled(!list.expired());
            if(list.expired()) heading.setText("Mac copy expired. Save a snapshot or open a fresh base.");
            for(int index : list.agenda()) {
                JSONObject item = list.rows.getJSONObject(index);
                LinearLayout line=new LinearLayout(this);
                line.setGravity(android.view.Gravity.CENTER_VERTICAL);
                if (Store.isBreak(item)) {
                    TextView pause = new TextView(this);
                    pause.setText("☕  " + item.getString("title"));
                    pause.setTextSize(Palette.body);
                    pause.setTextColor(palette.muted);
                    line.addView(pause,new LinearLayout.LayoutParams(0,-2,1));
                } else {
                    CheckBox box = new CheckBox(this);
                    box.setTextSize(Palette.body);
                    box.setButtonTintList(android.content.res.ColorStateList.valueOf(palette.accent));
                    box.setTextColor(item.getBoolean("done")?palette.muted:palette.ink);
                    box.setEnabled(!list.expired());
                    box.setText(Appearance.title(item));
                    box.setChecked(item.getBoolean("done"));
                    box.setOnClickListener(v -> {
                        try { list.toggle(this,index); render(); } catch(JSONException e) { failed(); }
                    });
                    line.addView(box,new LinearLayout.LayoutParams(0,-2,1));
                }
                TextView time=new TextView(this);
                time.setTextSize(12);
                time.setTextColor(Appearance.timeColor(item,palette));
                android.net.Uri event=Appearance.destination(item);
                time.setText(Appearance.time(this,item));
                float density=getResources().getDisplayMetrics().density;
                time.setGravity(android.view.Gravity.START | android.view.Gravity.CENTER_VERTICAL);
                time.setMinHeight((int)(40*density));
                if (list.canSchedule(index) && event==null) {
                    time.setText("Set time");
                    time.setContentDescription("Set time for "+Appearance.title(item));
                    time.setOnClickListener(v->schedule(list,index));
                }
                line.addView(time,0,new LinearLayout.LayoutParams((int)(124*density),-2));
                if(event!=null){
                    TextView calendar=new TextView(this);
                    calendar.setText("↗");
                    calendar.setTextSize(20);
                    calendar.setTextColor(palette.accent);
                    calendar.setGravity(android.view.Gravity.CENTER);
                    calendar.setContentDescription("Open calendar event for "+Appearance.title(item));
                    line.addView(calendar,new LinearLayout.LayoutParams((int)(40*density),(int)(40*density)));
                    calendar.setOnClickListener(v->{
                        try { startActivity(new Intent(Intent.ACTION_VIEW,event)); }
                        catch(ActivityNotFoundException e){ message("No app available to open Calendar."); }
                    });
                }
                rows.addView(line);
            }
            if(list.rows.length()==0){
                TextView empty = new TextView(this);
                empty.setText("No tasks");empty.setTextColor(palette.muted);
                rows.addView(empty);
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
