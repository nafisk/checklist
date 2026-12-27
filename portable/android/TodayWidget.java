package org.nafisk.checklist;

import android.app.PendingIntent;
import android.appwidget.*;
import android.content.*;
import android.widget.RemoteViews;
import org.json.*;

public final class TodayWidget extends AppWidgetProvider {
    static final String TOGGLE = "org.nafisk.checklist.TOGGLE";

    static void refresh(Context context) {
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        int[] ids = manager.getAppWidgetIds(new ComponentName(context,TodayWidget.class));
        new TodayWidget().onUpdate(context,manager,ids);
    }

    @Override public void onReceive(Context context, Intent intent) {
        String action = intent.getAction();
        if(TOGGLE.equals(action)) {
            try {
                Store state = Store.read(context);
                if(!state.expired() && state.token.equals(intent.getStringExtra("token"))) state.toggle(context,intent.getIntExtra("row",-1));
                else refresh(context);
            } catch(JSONException ignored) { refresh(context); }
        } else super.onReceive(context,intent);
    }

    @Override public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        RemoteViews card = new RemoteViews(context.getPackageName(), R.layout.today);
        Palette palette=Appearance.palette(context);
        int background = palette == Palette.Midnight ? R.drawable.card_midnight :
                palette == Palette.Daylight ? R.drawable.card_daylight : R.drawable.card_graphite;
        card.setInt(R.id.card,"setBackgroundResource",background);
        card.setTextColor(R.id.title,palette.accent);
        card.removeAllViews(R.id.tasks);
        card.setOnClickPendingIntent(R.id.title, PendingIntent.getActivity(context,0,
            new Intent(context,Home.class),PendingIntent.FLAG_IMMUTABLE));
        try {
            Store state = Store.read(context);
            int count = state.rows.length();
            String title = state.date.equals(Store.today()) ? "Today" : state.date;
            if(state.expired()) title="Expired · Open app";
            card.setTextViewText(R.id.title, title + (count>3 ? "   +" + (count-3) + " more" : "   ·   " + count));
            java.util.List<Integer> agenda = state.agenda();
            for(int i=0;i<Math.min(3,count);i++) {
                int index = agenda.get(i);
                JSONObject row = state.rows.getJSONObject(index);
                boolean done = row.getBoolean("done");
                RemoteViews cell = new RemoteViews(context.getPackageName(), R.layout.task);
                cell.setTextViewText(R.id.row,(Store.isBreak(row)?"☕  ":done?"☑  ":"☐  ")+row.getString("title"));
                cell.setTextColor(R.id.row,done?palette.accent:palette.ink);
                android.net.Uri event=Appearance.destination(row);
                cell.setTextViewText(R.id.time,Appearance.time(context,row)+(event==null?"":" ↗"));
                cell.setTextColor(R.id.time,event==null?palette.muted:palette.accent);
                if(event!=null)cell.setOnClickPendingIntent(R.id.time,PendingIntent.getActivity(context,100+i,
                    new Intent(Intent.ACTION_VIEW,event),PendingIntent.FLAG_IMMUTABLE));
                Intent toggle = new Intent(context,TodayWidget.class).setAction(TOGGLE).putExtra("token",state.token).putExtra("row",index);
                if (!state.expired() && !Store.isBreak(row)) cell.setOnClickPendingIntent(R.id.row, PendingIntent.getBroadcast(context,i,toggle,
                    PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_CANCEL_CURRENT));
                card.addView(R.id.tasks,cell);
            }
        } catch(JSONException unavailable) { card.setTextViewText(R.id.title,"Open Checklist"); }
        manager.updateAppWidget(ids,card);
    }
}
