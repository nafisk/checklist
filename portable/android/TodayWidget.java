package org.nafisk.checklist;

import android.app.PendingIntent;
import android.appwidget.*;
import android.content.*;
import android.widget.RemoteViews;
import org.json.*;

public final class TodayWidget extends AppWidgetProvider {
    static void refresh(Context context) {
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        int[] ids = manager.getAppWidgetIds(new ComponentName(context,TodayWidget.class));
        new TodayWidget().onUpdate(context,manager,ids);
    }

    @Override public void onReceive(Context context, Intent intent) {
        String action = intent.getAction();
        if(action!=null && action.startsWith("toggle.")) {
            try {
                Store state = Store.read(context);
                if(!state.expired() && action.equals("toggle."+state.token)) state.toggle(context,intent.getIntExtra("row",-1));
                else refresh(context);
            } catch(JSONException ignored) { refresh(context); }
        } else super.onReceive(context,intent);
    }

    @Override public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        RemoteViews card = new RemoteViews(context.getPackageName(), R.layout.today);
        card.removeAllViews(R.id.tasks);
        card.setOnClickPendingIntent(R.id.title, PendingIntent.getActivity(context,0,
            new Intent(context,Home.class),PendingIntent.FLAG_IMMUTABLE));
        try {
            Store state = Store.read(context);
            int count = state.rows.length();
            String title = state.date.equals(Store.today()) ? "Today" : state.date;
            if(state.expired()) title="Expired · Open app";
            card.setTextViewText(R.id.title, title + (count>3 ? "   +" + (count-3) + " more" : "   ·   " + count));
            for(int i=0;i<Math.min(3,count);i++) {
                JSONObject row = state.rows.getJSONObject(i);
                boolean done = row.getBoolean("done");
                RemoteViews cell = new RemoteViews(context.getPackageName(), R.layout.task);
                cell.setTextViewText(R.id.row,(done?"☑  ":"☐  ")+row.getString("title"));
                cell.setTextColor(R.id.row,done?0xff299fff:0xffeeeeee);
                Intent toggle = new Intent(context,TodayWidget.class).setAction("toggle."+state.token).putExtra("row",i);
                if (!state.expired()) cell.setOnClickPendingIntent(R.id.row, PendingIntent.getBroadcast(context,i,toggle,
                    PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_ONE_SHOT));
                card.addView(R.id.tasks,cell);
            }
        } catch(JSONException unavailable) { card.setTextViewText(R.id.title,"Open Checklist"); }
        manager.updateAppWidget(ids,card);
    }
}
