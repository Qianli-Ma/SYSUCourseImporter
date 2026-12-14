# SYSU Course Importer

A native macOS SwiftUI app for manually adding SYSU courses to Apple Calendar, one recurring course at a time.

## Before importing

1. Open `SYSUCourseImporter.xcodeproj` in Xcode.
2. In Signing & Capabilities, select your development team if Xcode requests one.
3. Run the app and grant Calendar access.
4. Enter the course name, teacher, teaching-building zone, room, weekday, periods, teaching weeks, the Monday date for teaching week 1, and an optional travel time in minutes.
5. Check the preview and select **Import this course**. For the first test, use a temporary calendar such as `SYSU Test`.

There is no bulk-import mode. Each click imports only the course currently shown in the form. The app prevents duplicate recurring series by matching the title and first start time, attaches Apple Maps-backed structured locations where possible, and falls back to the supplied building coordinates.

Travel time defaults to five minutes but can be changed from 1 to 240 minutes or disabled. It uses an undocumented EventKit setter and is skipped automatically when unavailable.

## Important calendar limitation

The schedule assumes teaching week N is exactly `the selected week-1 Monday + (N - 1) × 7 days`. Holiday cancellations and makeup classes are not applied automatically; enter separate series when the official schedule requires exceptions.
