Daymark
A native macOS timetable

Open Daymark.app and choose Add block (Command-N). Enter a task, select
its start date and time, and choose a duration. Click a saved block to
edit or delete it. The date arrows let you plan other days.

Choose Enable reminders in the planner and allow notifications in macOS.
Daymark schedules a local notification at each future start time when the
block’s reminder switch is on. Delivery follows macOS notification and
Focus settings. The timetable keeps counting down while the window is open.

Compact opens a floating timetable with the current or next block and
its countdown. The expand arrow returns to the planner. Keep on top pins
the full planner. If you close the window, the Daymark clock in your menu
bar can bring it back.

The app saves your timetable on this Mac in:
~/Library/Application Support/Daymark/Schedule.json

Build from source
Requires macOS 14 or later and Apple Command Line Tools. From this folder
run ./build.sh. The application will be in build/Daymark.app. The build
targets the Mac you run it on and executes the built-in schedule checks.

Design guided by Unslop by Damir Sokolovsky (https://github.com/heydamir/unslop)
and Ponytail (https://github.com/DietrichGebert/ponytail).
