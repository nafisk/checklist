package org.nafisk.checklist;

import android.content.Context;
import android.content.res.Configuration;
import android.net.Uri;
import java.time.*;
import java.time.format.DateTimeFormatter;
import java.util.Locale;
import java.util.regex.*;
import org.json.JSONObject;

final class Appearance {
    static final String[] themes = {"System","Graphite","Midnight","Daylight"};
    static int choice(Context context) {
        int value=context.getSharedPreferences("appearance",0).getInt("theme",0);
        return value>=0 && value<themes.length ? value : 0;
    }
    static Palette palette(Context context) {
        int choice = choice(context);
        boolean dark = (context.getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
                == Configuration.UI_MODE_NIGHT_YES;
        if(choice==2)return Palette.Midnight;
        if(choice==3 || (choice==0 && !dark))return Palette.Daylight;
        return Palette.Graphite;
    }

    private static final Pattern CLOCK = Pattern.compile("(\\d{1,2})(?::([0-5]\\d))?\\s*(AM|PM)?");
    static int[] minutes(String raw) {
        String[] parts = raw.trim().toUpperCase(Locale.US).split("\\s*[-–—]\\s*",-1);
        if(parts.length>2)return null;
        String suffix=null;
        int[] times=new int[parts.length];
        for(int i=parts.length-1;i>=0;i--) {
            Matcher m=CLOCK.matcher(parts[i]);
            if(!m.matches())return null;
            int hour=Integer.parseInt(m.group(1));
            int minute=m.group(2)==null ? 0 : Integer.parseInt(m.group(2));
            boolean inferred=m.group(3)==null && suffix!=null;
            if(m.group(3)!=null)suffix=m.group(3);
            if(suffix!=null) {
                if(hour<1 || hour>12)return null;
                hour=hour%12+(suffix.equals("PM")?12:0);
            } else if(m.group(2)==null || hour>23)return null;
            times[i]=hour*60+minute;
            if(inferred && times[i]>times[1])times[i]=(times[i]+720)%1440;
        }
        return times;
    }

    static String clock(String raw) {
        int[] times = minutes(raw);
        if (times == null) return raw;
        String[] parts = new String[times.length];
        for(int i=0;i<times.length;i++)parts[i]=label(LocalTime.of(times[i]/60,times[i]%60));
        return String.join("–",parts);
    }

    private static String label(LocalTime value) {
        return value.format(DateTimeFormatter.ofPattern("hh:mm a",Locale.US));
    }

    static Uri destination(JSONObject item) {
        JSONObject event=item.optJSONObject("event");
        if(event==null)return null;
        String url=event.optString("url");
        if(url.length()>2048 || url.contains("#") || url.chars().anyMatch(Character::isISOControl))return null;
        Matcher parts=Pattern.compile("https://(?:calendar|www)\\.google\\.com/calendar/(?:u/[0-9]+/)?(event|r/eventedit/[^?]+)(?:\\?(.*))?").matcher(url);
        if(!parts.matches())return null;
        boolean edit=!parts.group(1).equals("event");
        String id=edit?parts.group(1).substring(12):null;
        if(!edit && parts.group(2)!=null){
            for(String field:parts.group(2).split("&")){
                if(!field.startsWith("eid="))continue;
                if(id!=null)return null;
                id=field.substring(4);
            }
        }
        if(id==null || !id.matches("[A-Za-z0-9_+-]+(?:=|%3[Dd]){0,2}"))return null;
        return Uri.parse("https://calendar.google.com/calendar/"+(edit?"r/eventedit/":"event?eid=")+id);
    }

    static boolean habit(JSONObject row) {
        String title = row.optString("title");
        return title.length()>7 && title.endsWith(" #habit");
    }

    static String title(JSONObject row) {
        String title = row.optString("title");
        return habit(row) ? title.substring(0,title.length()-7)+" ⟳" : title;
    }

    static int timeColor(JSONObject row, Palette palette) {
        if (habit(row)) return palette==Palette.Daylight ? 0xff7350be : 0xffbeacff;
        return destination(row)==null ? palette.muted : palette.accent;
    }

    static String time(Context c, JSONObject item) {
        String raw=item.optString("time");
        if(destination(item)==null)return clock(raw);
        JSONObject event=item.optJSONObject("event");
        if(event.optBoolean("cancelled"))return "Canceled";
        String day=item.optString("effectiveDay",item.optString("day"));
        if((!event.optString("day").equals(day)) ||
           !clock(raw).equals(clock(event.optString("time"))))return (raw.isEmpty()?"":clock(raw)+" · ")+"Check event";
        long start=event.optLong("start",-1),end=event.optLong("end",-1);
        if(start>=0 && start<=4102444800L &&
                c.getSharedPreferences("appearance",0).getBoolean("local",false)) {
            ZonedDateTime first=Instant.ofEpochSecond(start).atZone(ZoneId.systemDefault());
            if(!first.withZoneSameInstant(ZoneId.of("America/New_York")).toLocalDate().toString().equals(event.optString("day")))
                return raw.isEmpty()?"Calendar":clock(raw);
            String prefix=first.toLocalDate().toString().equals(event.optString("day"))?"":first.toLocalDate().toString().substring(5)+" ";
            String until=end>start && end<=start+86400?"–"+label(Instant.ofEpochSecond(end).atZone(first.getZone()).toLocalTime()):"";
            return prefix+label(first.toLocalTime())+until+" "+first.format(DateTimeFormatter.ofPattern("z",Locale.US));
        }
        return raw.isEmpty()?"Calendar":clock(raw);
    }
}
