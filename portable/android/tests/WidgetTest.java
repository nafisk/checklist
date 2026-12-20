package org.nafisk.checklist;
import android.app.*;
import android.content.*;
import android.os.Bundle;
import org.json.*;

public class WidgetTest extends Instrumentation {
    @Override public void onCreate(Bundle args) { super.onCreate(args); start(); }
    @Override public void onStart() {
        Bundle result = new Bundle();
        try {
            Context c = getTargetContext();
            String date = Store.today();
            JSONObject task = new JSONObject().put("title","Read sample").put("done",false)
                .put("time","").put("id","example").put("day",date);
            JSONObject base = new JSONObject().put("date",date).put("savedDate",date)
                .put("baseDigest","sample").put("baseRevision",4).put("version",1).put("selectionID","example")
                .put("groups",new JSONArray().put(new JSONArray()).put(new JSONArray().put(task)).put(new JSONArray()));
            Store.fresh(base).save(c, Store.read(c).token);
            TodayWidget w = new TodayWidget();
            Intent click = new Intent(c,TodayWidget.class).setAction(TodayWidget.TOGGLE).putExtra("token",Store.read(c).token).putExtra("row",0);
            w.onReceive(c,click);
            w.onReceive(c,click);
            JSONObject out = Store.read(c).export().getJSONArray("changes").getJSONObject(0);
            if (!out.getBoolean("done") || !out.getString("id").equals("example") || !out.getString("op").equals("set"))
                throw new AssertionError("Lost update");
            result.putString("result","PASS Android widget handler, replay prevention and proposal export");
            finish(Activity.RESULT_OK,result);
        } catch(Throwable t) {
            result.putString("result","FAILED "+t.toString());
            finish(Activity.RESULT_CANCELED,result);
        }
    }
}
