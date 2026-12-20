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
    static Palette palette(Context context) {
        int choice = context.getSharedPreferences("appearance",0).getInt("theme",0);
        boolean dark = (context.getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
                == Configuration.UI_MODE_NIGHT_YES;
        if(choice==2)return Palette.Midnight;
        if(choice==3 || (choice==0 && !dark))return Palette.Daylight;
        return Palette.Graphite;
    }

    private static final Pattern CLOCK = Pattern.compile("(\\d{1,2})(?::([0-5]\\d))?\\s*(AM|PM)?");
    static String clock(String raw) {
        String[] parts = raw.trim().toUpperCase(Locale.US).split("\\s*[-–—]\\s*",-1);
        if(parts.length>2)return raw;
        String suffix=null;
        int[] times=new int[parts.length];
        for(int i=parts.length-1;i>=0;i--) {
            Matcher m=CLOCK.matcher(parts[i]);
            if(!m.matches())return raw;
            int hour=Integer.parseInt(m.group(1));
            int minute=m.group(2)==null ? 0 : Integer.parseInt(m.group(2));
            boolean inferred=m.group(3)==null && suffix!=null;
            if(m.group(3)!=null)suffix=m.group(3);
            if(suffix!=null) {
                if(hour<1 || hour>12)return raw;
                hour=hour%12+(suffix.equals("PM")?12:0);
            } else if(m.group(2)==null || hour>23)return raw;
            times[i]=hour*60+minute;
            if(inferred && times[i]>times[1])times[i]=(times[i]+720)%1440;
        }
        for(int i=0;i<times.length;i++)parts[i]=label(LocalTime.of(times[i]/60,times[i]%60));
        return String.join("–",parts);
    }

    private static String label(LocalTime value) {
        return value.format(DateTimeFormatter.ofPattern(value.getMinute()==0?"h a":"h:mm a",Locale.US));
    }

    static Uri destination(JSONObject item) {
        JSONObject event=item.optJSONObject("event");
        if(event==null)return null;
        String url=event.optString("url");
        return url.length()<=2048 && url.matches("https://(?:calendar|www)\\.google\\.com/calendar/(?:u/\\d+/)?(?:event\\?eid=[A-Za-z0-9_=%+.-]+|r/eventedit/[A-Za-z0-9_=%+.-]+)(?:[?&][A-Za-z0-9_=%+&.-]+)?")
            ? Uri.parse(url):null;
    }

    static String time(Context c, JSONObject item) {
        String raw=item.optString("time");
        if(destination(item)==null)return clock(raw);
        JSONObject event=item.optJSONObject("event");
        if(event.optBoolean("cancelled"))return "Canceled";
        String day=item.optString("day");
        if((day.length()==10 && !event.optString("day").equals(day)) ||
           !clock(raw).equals(clock(event.optString("time"))))return "Check event";
        long start=event.optLong("start",-1),end=event.optLong("end",-1);
        if(start>=0 && start<=4102444800L &&
                c.getSharedPreferences("appearance",0).getBoolean("local",false)) {
            ZonedDateTime first=Instant.ofEpochSecond(start).atZone(ZoneId.systemDefault());
            String prefix=first.toLocalDate().toString().equals(event.optString("day"))?"":first.toLocalDate().toString().substring(5)+" ";
            String until=end>start && end<=start+86400?"–"+label(Instant.ofEpochSecond(end).atZone(first.getZone()).toLocalTime()):"";
            return prefix+label(first.toLocalTime())+until+" "+first.format(DateTimeFormatter.ofPattern("z",Locale.US));
        }
        return raw.isEmpty()?"Calendar":clock(raw);
    }
}
