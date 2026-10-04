# Circle — iOS App

Native iOS app (SwiftUI) for **Circle**, the private community/event app:
build circles of people, create events, RSVP, verify attendance by QR or
geofence, share albums and chats, split costs.

- **Language:** Swift 5 · **UI:** SwiftUI · **Storage:** SwiftData
- **Target:** iOS 17+ · **Built with:** Xcode 16
- **Dependencies:** zero — stdlib + SwiftUI + SwiftData + AVFoundation +
  CoreLocation + PhotosUI only.

## Project layout

```
Circle.xcodeproj/          Xcode project (generated — see tools/)
Circle/
  CircleApp.swift           App entry + SwiftData container
  Info.plist                Bundle config + privacy usage strings
  Models/                   SwiftData models
    Enums.swift             RSVPStatus, Recurrence, CheckInMethod
    CircleGroup.swift       (named CircleGroup: `Circle` collides with SwiftUI.Circle)
    CircleMember.swift
    Event.swift
    EventInvite.swift
    RSVP.swift              RSVP = assumed attendance
    Attendee.swift          verified presence (QR / geofence / manual)
    ChatMessage.swift
    EventPhoto.swift
    Expense.swift
  ViewModels/
    CreateEventViewModel.swift
    EventDetailViewModel.swift
  Services/
    QRCodeService.swift      CoreImage QR generation + QRCodeImageView
    LocationCheckInService.swift  CLCircularRegion monitoring
    CostSplitCalculator.swift     equal-split math
    RecapService.swift       v1 placeholder (see below)
    SeedData.swift           first-launch demo content
    PreviewHelper.swift      in-memory container for #Preview
  Views/
    MainTabView.swift        Circles | Events | Create | Chat | Profile
    Circles/                 list, detail, create/edit, member + shared history
    Events/                  list, detail, create, RSVP, chat, album, costs,
                             attendance, admission QR
    QR/                      AVFoundation camera scanner (no dependencies)
    Chat/                    all event chats
    Profile/                 display name, stats, my circles
    Shared/                  AvatarView, EmptyStateView, Color+Hex
  Assets.xcassets/           App icon (concentric circles) + AccentColor
tools/
  gen_pbxproj.py             regenerates project.pbxproj from the source tree
```

## Build

1. Open `Circle.xcodeproj` in Xcode 16+.
2. Select the **Circle** target → **Signing & Capabilities**:
   - Set **Team** to your Apple Developer team.
   - Bundle ID is `com.banorinc.circle` (change if it collides).
3. Pick an iPhone simulator (iOS 17+) and press **Run** (⌘R).

The app ships with demo content on first launch (a Family circle and a
sample cookout) so TestFlight testers see a lived-in app. Delete it in-app
or wipe via Settings → app → Delete App.

### Regenerating the project file

If you add/remove source files, regenerate:

```bash
python3 tools/gen_pbxproj.py
```

## TestFlight

1. Set the Development Team (above) and bump **Marketing Version** if needed.
2. **Product → Archive**, then **Distribute App → App Store Connect**.
3. In App Store Connect, add the build to TestFlight and invite testers.

Note: archiving requires a Mac with Xcode — this repo was scaffolded on
Linux and has not been compiled. Open it in Xcode and fix any issues the
compiler reports before archiving.

## Privacy

`Info.plist` declares why the app needs sensitive access:

- **Camera** — scanning admission QR codes at venues.
- **Location (Always)** — geofence check-in when you arrive at a venue.
- Photo library access uses the system photo picker (no direct access).

## v1 placeholders / v2 roadmap

- **Recap reels** — `RecapService` is a stub. Planned: `AVMutableComposition`
  slideshow from event photos + `AVAssetExportSession` → shareable MP4.
- **Recurring series** — recurrence is stored and badged; expanding a rule
  into dated occurrences is future work.
- **Backend sync** — all data is local (SwiftData). Multi-device sync,
  invitations, and push notifications need a server component.
- **Limited profiles** — member profiles show essentials + shared history;
  the full privacy gating is UI-level in v1.
