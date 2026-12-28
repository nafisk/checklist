package org.nafisk.checklist;

import android.content.Context;
import org.json.*;
import java.time.*;
import java.util.*;

final class Store {
    final JSONObject base;
    final JSONArray rows;
    final String token;
    final String date;

    static String today() { return LocalDate.now(ZoneId.of("America/New_York")).toString(); }

    Store(JSONObject state) throws JSONException {
        base = state.optJSONObject("base");
        rows = state.getJSONArray("rows");
        token = state.getString("token");
        date = base == null ? today() : state.getString("date");
    }

    static Store read(Context context) throws JSONException {
        String data = context.getSharedPreferences("local", 0).getString("list", null);
        if (data != null) return new Store(new JSONObject(data));
        return new Store(new JSONObject().put("token","empty").put("date",today()).put("rows",new JSONArray()));
    }

    static boolean isBreak(JSONObject row) { return "break".equals(row.optString("kind")); }

    static boolean validTitle(String value) {
        return !value.trim().isEmpty() && value.codePointCount(0,value.length())<=500 &&
            value.codePoints().noneMatch(c -> Character.isISOControl(c) || c==0x061c || c==0x200e || c==0x200f
                || (c>=0x2028 && c<=0x202e) || (c>=0x2066 && c<=0x2069));
    }

    static Store fresh(JSONObject base) throws JSONException {
        JSONArray rows = new JSONArray();
        if (base != null) {
            JSONArray groups = base.getJSONArray("groups");
            if (groups.length()!=3 || base.getInt("version")!=1 || !today().equals(base.getString("date"))
                || !today().equals(base.getString("savedDate"))) throw new JSONException("Stale base");
            for(String key : new String[]{"selectionID","baseDigest","baseRevision"}) base.get(key);
            Set<String> ids = new HashSet<>();
            // Android imports Today only. Keep the comparison copy free of private event details.
            JSONArray source = groups.getJSONArray(1);
            JSONArray original = new JSONArray();
            base = new JSONObject(base, new String[]{"version","selectionID","baseRevision","baseDigest","date"});
            base.put("groups",new JSONArray().put(new JSONArray()).put(original).put(new JSONArray()));
            for(int i=0;i<source.length();i++) {
                JSONObject item = source.getJSONObject(i);
                if (!(item.get("done") instanceof Boolean) || !(item.get("id") instanceof String)
                    || item.getString("id").isEmpty() || !ids.add(item.getString("id"))
                    || !(item.get("title") instanceof String) || !(item.get("time") instanceof String)
                    || item.getString("title").isEmpty()) throw new JSONException("Invalid row");
                android.net.Uri url=Appearance.destination(item);
                if(url==null)item.remove("event");
                else item.getJSONObject("event").put("url",url.toString());
                original.put(new JSONObject(item,new String[]{"id","done","time"}));
                rows.put(new JSONObject(item,new String[]{"id","day","title","time","done","kind","event","effectiveDay"}));
            }
        }
        return new Store(new JSONObject().put("base",base).put("rows",rows)
            .put("date",today()).put("token",UUID.randomUUID().toString()));
    }

    void save(Context context, String expected) throws JSONException {
        if (!read(context).token.equals(expected)) throw new JSONException("Changed");
        String data = new JSONObject().put("base",base).put("rows",rows).put("date",date)
            .put("token",UUID.randomUUID().toString()).toString();
        if(!context.getSharedPreferences("local",0).edit().putString("list",data).commit())
            throw new JSONException("Unable to save");
        TodayWidget.refresh(context);
    }

    // Keep proposal and widget identities in file order. Only sort the displayed indices.
    List<Integer> agenda() throws JSONException {
        List<Integer> order = new ArrayList<>();
        int[] starts = new int[rows.length()];
        for (int i=0; i<rows.length(); i++) {
            int[] time = Appearance.minutes(rows.getJSONObject(i).optString("time"));
            starts[i] = time == null ? 1440 : time[0];
            order.add(i);
        }
        order.sort(Comparator.comparingInt(i -> starts[i]));
        return order;
    }

    boolean expired() { return base != null && !date.equals(today()); }

    boolean canSchedule(int i) throws JSONException {
        JSONObject row = rows.getJSONObject(i);
        return !expired() && !isBreak(row) && row.optString("time").isEmpty();
    }

    void schedule(Context context, int i, String time) throws JSONException {
        if (!canSchedule(i) || !time.matches("([01][0-9]|2[0-3]):[0-5][0-9]")) throw new JSONException("Invalid start time");
        if (base!=null) {
            JSONObject before = base.getJSONArray("groups").getJSONArray(1).optJSONObject(i);
            if (before!=null && !before.has("time")) before.put("time","");
        }
        rows.getJSONObject(i).put("time",time);
        save(context,token);
    }

    void toggle(Context context, int i) throws JSONException {
        if (expired()) throw new JSONException("Expired");
        JSONObject row = rows.getJSONObject(i);
        if (isBreak(row)) throw new JSONException("Breaks cannot be completed");
        row.put("done", !row.getBoolean("done"));
        save(context, token);
    }

    JSONObject export() throws JSONException {
        if (base==null || expired()) {
            JSONArray tasks = new JSONArray();
            for(int i=0;i<rows.length();i++)
                tasks.put(new JSONObject(rows.getJSONObject(i),new String[]{"id","day","title","time","done","kind"}));
            return new JSONObject().put("date", base==null?today():date).put("tasks", tasks);
        }
        JSONObject draft = new JSONObject(base, new String[]{"version","selectionID","baseRevision","baseDigest","date"});
        JSONArray changes = new JSONArray();
        JSONArray original = base.getJSONArray("groups").getJSONArray(1);
        for(int i=0;i<rows.length();i++) {
            JSONObject row = rows.getJSONObject(i);
            boolean add = i>=original.length();
            if (!add) {
                JSONObject before = original.getJSONObject(i);
                if (before.has("time") && !before.getString("time").equals(row.getString("time"))) {
                    if (isBreak(row) || !before.getString("time").isEmpty() || !row.getString("time").matches("([01][0-9]|2[0-3]):[0-5][0-9]"))
                        throw new JSONException("Invalid start time");
                    JSONObject change = new JSONObject(row,new String[]{"id","title","time","done"});
                    changes.put(change.put("day",date).put("op","set"));
                    continue;
                }
                if (before.getBoolean("done")==row.getBoolean("done")) continue;
            }
            if(add) {
                JSONObject change = new JSONObject(row,new String[]{"title","time","done","kind"});
                changes.put(change.put("day",date).put("op","add"));
            } else {
                changes.put(new JSONObject(row,new String[]{"id","done"}).put("op","complete"));
            }
        }
        if(changes.length()==0 || changes.length()>250) throw new JSONException("No valid edits");
        return draft.put("agent","Checklist Android").put("changes",changes);
    }
}
