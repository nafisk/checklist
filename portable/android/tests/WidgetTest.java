package org.nafisk.checklist;
import android.app.*;
import android.content.*;
import android.os.Bundle;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.view.View;
import android.widget.CheckBox;
import java.io.FileOutputStream;
import java.util.ArrayList;
import java.util.concurrent.FutureTask;
import org.json.*;

public class WidgetTest extends Instrumentation {
    @Override public void onCreate(Bundle args) { super.onCreate(args); start(); }
    private void captureHome(Context c) throws Exception {
        Activity home = startActivitySync(new Intent(c, Home.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
        waitForIdleSync();
        FutureTask<Bitmap> draw = new FutureTask<>(() -> {
            View page = home.findViewById(android.R.id.content);
            ArrayList<View> matches = new ArrayList<>();
            page.findViewsWithText(matches, "Review project notes", View.FIND_VIEWS_WITH_TEXT);
            if (matches.size() != 1 || !(matches.get(0) instanceof CheckBox) ||
                !((CheckBox) matches.get(0)).isChecked()) throw new AssertionError("Expected a checked task");
            if (page.getWidth() <= 0 || page.getHeight() <= 0) throw new AssertionError("Unlock the emulator");
            Bitmap image = Bitmap.createBitmap(page.getWidth(), page.getHeight(), Bitmap.Config.ARGB_8888);
            Canvas canvas = new Canvas(image);
            android.graphics.drawable.Drawable background = home.getWindow().getDecorView().getBackground();
            if (background != null) background.draw(canvas);
            page.draw(canvas);
            return image;
        });
        try {
            runOnMainSync(draw);
            Bitmap image = draw.get();
            try (FileOutputStream file = c.openFileOutput("home.png", Context.MODE_PRIVATE)) {
                if (!image.compress(Bitmap.CompressFormat.PNG, 100, file)) throw new AssertionError("PNG failed");
            }
        } finally { runOnMainSync(home::finish); }
    }

    @Override public void onStart() {
        Bundle result = new Bundle();
        try {
            Context c = getTargetContext();
            try (java.io.InputStream stream = c.getResources().openRawResource(R.raw.contracts);
                 java.util.Scanner scanner = new java.util.Scanner(stream,"UTF-8")) {
                JSONObject vectors = new JSONObject(scanner.useDelimiter("\\A").next());
                JSONArray clocks = vectors.getJSONArray("clocks"), links = vectors.getJSONArray("links");
                for(int i=0;i<clocks.length();i++) {
                    JSONArray pair=clocks.getJSONArray(i);
                    if(!Appearance.clock(pair.getString(0)).equals(pair.getString(1)))throw new AssertionError("Clock "+i);
                }
                for(int i=0;i<links.length();i++) {
                    JSONArray pair=links.getJSONArray(i);
                    JSONObject event=new JSONObject().put("url",pair.getString(0));
                    android.net.Uri url=Appearance.destination(new JSONObject().put("event",event));
                    if(!(url==null?"":url.toString()).equals(pair.getString(1)))throw new AssertionError("Link "+i);
                }
            }
            c.getSharedPreferences("appearance",0).edit().putInt("theme",2).commit();
            if(Appearance.palette(c)!=Palette.Midnight ||
               !Appearance.clock("14:00").equals("02:00 PM"))throw new AssertionError("Theme or time");
            String date = Store.today();
            JSONObject task = new JSONObject().put("title","Review project notes").put("done",false)
                .put("time","").put("id","example").put("day",date);
            task.put("event",new JSONObject().put("url","https://calendar.google.com/calendar/event?eid=example").put("day",date).put("time","14:00"));
            task.put("time","14:00");
            if(Appearance.destination(task)==null)throw new AssertionError("Missing link");
            JSONObject example=new JSONObject(task.toString());
            if(Store.validTitle("bad\nline") || Store.validTitle("bad\u202e"))throw new AssertionError("Title");
            example.put("day","2026-12-19");
            example.getJSONObject("event").put("day","2026-12-19").put("url","https://www.google.com/calendar/event?action=VIEW&eid=example&tok=dummy")
                .put("start",1797706800L).put("end",1797708600L);
            c.getSharedPreferences("appearance",0).edit().putBoolean("local",true).commit();
            if(!Appearance.time(c,example).contains("–") || !Appearance.destination(example).toString().endsWith("eid=example"))
                throw new AssertionError("Invalid timestamps or unsafe query");
            c.getSharedPreferences("appearance",0).edit().putBoolean("local",false).commit();
            JSONObject base = new JSONObject().put("date",date).put("savedDate",date)
                .put("baseDigest","sample").put("baseRevision",4).put("version",1).put("selectionID","example")
                .put("groups",new JSONArray().put(new JSONArray()).put(new JSONArray().put(task)).put(new JSONArray()));
            Store offline = new Store(new JSONObject().put("date","2001-01-01").put("token","local")
                .put("rows",new JSONArray()));
            if(!offline.date.equals(date))throw new AssertionError("Stale local date");
            JSONObject copy = new JSONObject(base.toString());
            copy.getJSONArray("groups").getJSONArray(1).getJSONObject(0).put("time","").remove("event");
            Store flexible = Store.fresh(copy);
            flexible.save(c,Store.read(c).token);
            Store.read(c).schedule(c,0,"08:15");
            JSONObject scheduled = Store.read(c).export().getJSONArray("changes").getJSONObject(0);
            if (!scheduled.getString("op").equals("set") || !scheduled.getString("time").equals("08:15") ||
                !scheduled.getString("id").equals("example") || scheduled.has("event")) throw new AssertionError("Wrong schedule");
            Store imported = Store.fresh(base);
            if(imported.base.toString().contains("event"))throw new AssertionError("Private comparison copy");
            Store expired = new Store(new JSONObject().put("date","2001-01-01").put("token","old")
                .put("base",imported.base).put("rows",imported.rows));
            JSONObject snapshot = expired.export().getJSONArray("tasks").getJSONObject(0);
            if(snapshot.has("event") || !snapshot.getString("title").equals(task.getString("title")))
                throw new AssertionError("Expired snapshot");
            imported.rows.put(new JSONObject().put("kind","break").put("title","Walk")
                .put("time","13:30-13:45").put("done",false));
            if (imported.agenda().get(0)!=1) throw new AssertionError("Wrong break order");
            if (!Store.isBreak(imported.export().getJSONArray("changes").getJSONObject(0)))
                throw new AssertionError("Missing break");
            imported.save(c, Store.read(c).token);
            try { Store.read(c).toggle(c,1); throw new AssertionError("Completed a break"); }
            catch(JSONException expected) {}
            TodayWidget w = new TodayWidget();
            Intent click = new Intent(c,TodayWidget.class).setAction(TodayWidget.TOGGLE).putExtra("token",Store.read(c).token).putExtra("row",0);
            w.onReceive(c,click);
            w.onReceive(c,click);
            JSONObject out = Store.read(c).export().getJSONArray("changes").getJSONObject(0);
            if (out.has("event") || !out.getBoolean("done") || !out.getString("id").equals("example") || !out.getString("op").equals("complete") || out.length()!=3)
                throw new AssertionError("Lost update");
            captureHome(c);
            result.putString("result","PASS Android widget handler, replay prevention and proposal export");
            finish(Activity.RESULT_OK,result);
        } catch(Throwable t) {
            result.putString("result","FAILED "+t.toString());
            finish(Activity.RESULT_CANCELED,result);
        }
    }
}
