# DayMark

Daymark is a native macOS timetable with a live 24-hour dial and a floating countdown.

## Plan your day

Type a task in the main window or press **Command-N** to focus the task field. Daymark suggests the next free start time and a 30-minute duration. Type a start time like `9am` or `18:30` directly into **Start**, or click the clock ring. Use **Length** to change the duration. Press **Return** or click **Add task**. Click a task to edit it and click the day heading to plan another date.

Choose **Mini window** to keep the current or next task visible while you work. Find Mac reminders, phone reminders, and window pinning in the **…** menu. The menu bar clock brings Daymark back if you close its window.

## Android reminders

1. [Add your Google account to macOS Calendar](https://support.google.com/calendar/answer/99358). Use the same account in Google Calendar on Android and [allow its notifications](https://support.google.com/calendar/answer/37242?co=GENIE.Platform%3DAndroid).
2. In Daymark, open **… → Phone reminders**, allow Calendar access, and choose a writable Google calendar. A private calendar dedicated to Daymark keeps your routine separate from shared calendars.
3. Add a future task with reminders enabled and check that its event appears in Google Calendar on your phone. Daymark sets an alert at the start time. Allow time for calendar sync when testing. If events appear without an alert, set the dedicated Google calendar’s default event notification to **At time of event**.

Daymark mirrors upcoming tasks that have reminders enabled. Editing or deleting those tasks updates the calendar. Disconnecting removes upcoming events created by Daymark from the selected calendar.

## Build

Requires macOS 14 or later and Apple Command Line Tools. Run `./build.sh` to build the app and execute its built-in checks. The app and ZIP are in `build/`.

Daymark saves its schedule locally in `~/Library/Application Support/Daymark/Schedule.json`. Connecting a Google calendar sends task names and times to that chosen calendar.

Design guided by [Unslop](https://github.com/heydamir/unslop) and [Ponytail](https://github.com/DietrichGebert/ponytail).
