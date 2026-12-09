# TC SG LMS — Tertiary Courses Singapore learner app (iOS)

[![Download on the App Store](https://img.shields.io/badge/Download_on_the-App_Store-0D96F6?logo=apple&logoColor=white)](https://apps.apple.com/app/tertiary-courses/id6787036413)

Native SwiftUI app for **learners and trainers** of
[Tertiary Courses Singapore](https://www.tertiarycourses.com.sg/). It is the
phone version of the LMS on www.tertiarycourses.com.sg.

- **Sign in** with an emailed one-time code or the website password (learner or trainer login).
- **Face ID and Keep me signed in** — unlock with Face ID (or the passcode); stay signed in for 1, 3, 7 or 30 days, or be asked every time (Account > Sign-in).
- **My Classes** — current, upcoming and past classes; venue / online link. A trainer sees the
  classes they teach (WSQ and non-WSQ) beside the classes they attend, tagged Teaching / Attending.
- **Class page** — the website's sections: E-Attendance, Announcements, Virtual Class Link, Courseware,
  Lesson (topics, links, videos, quizzes), Course Survey and Certificate; trainers also post announcements,
  show quiz and Practice Exam QR codes and read the Course Feedback Summary. Open Practice Exam signs
  you straight in, in the AI Exams app when it is installed, otherwise in the browser.
- **Trainer attendance** — take attendance per session and show the check-in QR.
- **Digital attendance** — learners check in to the current session.
- **Class reminders** — local notifications 3 days before, the evening before each class day and an
  hour before class (no push service; scheduled on the device from the class list).
- **Class materials** — slides, learner guide, lesson plan, labs and certificates open in an in-app viewer.
- **In-house feedback survey** — the site's own course survey, once per class.
- **Quizzes** — lesson quizzes the trainer sets for a class: answer, submit, see the score; the site scores and records each attempt.
- **Calendar** — a month grid of class days (TIA TMS layout); add them to the iPhone calendar.
- **Learner tabs** — My Classes, Calendar, Certificates, Browse, Support. Browse is the course catalog with
  favourites; Support emails feedback to the academy. Profile, sign-in settings, reminders, billing, sign out and
  account deletion open from **My Profile** in the home header (trainer and staff views keep an Account tab).
- **Roles** — anyone with more than one role switches with "View as": Learner, Trainer, Admin (Current, Upcoming
  and Past classes and the calendar; tap a class for its learners with contact details and sessions attended,
  the Course Feedback Summary and each review), Developer (course list, opening on Enabled, then Disabled and
  All, and a course page with funding validity, course type,
  training and assessment hours, every courseware link and the Practice Exam switch), Marketing and Franchise Admin (dashboards).
- **Profile** — edit name and phone; Light / Dark / System appearance saved to the account.
- **Courses** — the public non-WSQ catalog (the Browse tab for learners); **account deletion** under My Profile / Account.
- **Favourites** — star a course on its card or course page; All / Favourites switch in Browse Courses and
  My Favourites in My Profile > Explore. One list with the website's Browse Courses page
  (`mobileapi/learner/favourites`, `learner/favourite`), so it can include funded courses starred on the web.

## Sister apps

The same code ships as three apps; only `TertiaryCoursesApp/Site.swift`,
`project.yml`, the icon and the bundled catalog differ.

| App | Site | Repo |
|---|---|---|
| TC SG LMS (was TC LMS SG; renamed in 1.15) | www.tertiarycourses.com.sg | this repo (shared source lives here) |
| TC LMS MY | www.tertiarycourses.com.my | `tertiarycoursesmyapp` |
| TC LMS GH | www.tertiarycourses.com.gh | `tertiarycoursesghapp` |

After changing shared code here, run `scripts/sync_variant.sh ../tertiarycoursesmyapp`
(and `…ghapp`) to copy it across.

## Backend

Each app talks only to its own site's `/mobileapi/*` JSON API (module
`MMD_MobileApi` in the `ai-mms` storefront, documented in its
`docs/mobile-learner-api.md`). No keys are shipped in the app; learners
authenticate with their own account and get a bearer token kept in the Keychain.

## Build

Requires Xcode 26 and XcodeGen. Minimum iOS 17.

```sh
xcodegen generate
xcodebuild -project TertiaryCourses.xcodeproj -scheme TertiaryCourses \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max' build
```

- `scripts/make_icon.swift SG <out.png>` — renders the TC LMS icon.
- `scripts/snapshot_catalog.sh` — refreshes the bundled offline catalog from the site.
- `scripts/screenshots.sh <dir> <simulator-udid>` — App Store screenshots using the App Review sample account.
- `ci/mock/` — canned API replies for a DEBUG build with no network sign-in: launch with
  `SIMCTL_CHILD_MOCK_DIR=$PWD/ci/mock SIMCTL_CHILD_UITEST_SIGNIN='learner@example.com|x' SIMCTL_CHILD_START_TAB=4`
  plus `SIMCTL_CHILD_OPEN_SCREEN=catalog|favourites`, `SIMCTL_CHILD_OPEN_FAVOURITE=<course id>` or
  `SIMCTL_CHILD_CATALOG_SEGMENT=favourites`.

## Preview

| My Classes | Browse | My Profile | Teaching a class |
|---|---|---|---|
| ![](ci/screenshots/APP_IPHONE_67/01-classes.png) | ![](ci/screenshots/APP_IPHONE_67/02-browse.png) | ![](ci/screenshots/APP_IPHONE_67/07-profile.png) | ![](ci/screenshots/APP_IPHONE_67/08-trainer-class.png) |
