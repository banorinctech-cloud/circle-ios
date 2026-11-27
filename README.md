# Circle

Circle is a small social app for planning things with a few close groups of people. You make a circle — family, your party crew, the work group — invite the people in it, and use it to plan events together: when and where, who's coming, who owes what, and what people said about it.

It's live on TestFlight: 1.0 (build 72). The December work is about finishing the app, not adding features: fixing the few rough edges that are left, then shipping.

## What it does

- Circles. A circle is a group of people with a name, a short description, and a colour. Members are added by QR code, by invite code, or by an invite link. Circles are private by default; you can make one public, and public circles show up in Discover for people nearby.
- Events. An event belongs to a circle, has a start and end time and a place, and invites everyone in the circle. Members RSVP — Going, Maybe, or Can't go — and can bring plus-ones.
- Chat. Every event has a chat thread. Members see messages in real time.
- Expenses. Members log what they paid for an event, and everyone can see who owes what.
- Invites and joins. A circle can let any member invite people, or only the owner. If a circle turns on "Approve new members", join requests need an owner's approval first.
- Push notifications. New events, RSVPs, chat messages, join requests, and reminders arrive as push notifications. Tapping one opens the event or the circle.

## How it works

Circle is a SwiftUI app backed by Supabase. On the device, SwiftData holds the local copy of circles, events, messages, expenses, and RSVPs. The server is the source of truth, and the app syncs on launch, on pull-to-refresh, and after every change.

- CircleApp.swift — the app entry point, sign-in, and launch flow.
- MainTabView.swift — the five tabs: Circles, Events, Create, Chat, Profile.
- CirclesListView.swift — my circles, public circles nearby, QR-code joining, and the route a tapped push notification takes (see "Push notifications" below).
- CircleDetailView.swift — the circle page: members, events, invites, and privacy settings.
- EventsListView.swift — all events across your circles, in one list.
- EventDetailView.swift — one event: details, RSVP, chat, expenses.
- RSVPControl.swift — the Going / Maybe / Can't go picker.
- ProfileView.swift — your profile, app settings, and sign-out.
- PushNotifications.swift — registers the device for push and handles incoming notifications.
- SupabaseService.swift — all Supabase access: auth, sync, invites, join requests, and push.
- SupabaseClient.swift — the Supabase client and the service configuration.
- PreviewHelper.swift — the shared in-memory container used by Xcode previews.
- SeedData.swift — deleted. First launch is empty; there is no demo content. See "Cleanup" below.

## Backend pieces

- Supabase. Postgres, auth (Sign in with Apple and Google), and realtime. `SupabaseService` talks to it over the REST API.
- Railway relay. Push notifications are sent by a small Python relay on Railway. Database triggers call a webhook, the relay checks the APNs credentials, and Apple delivers the notification. The relay expects a JSON webhook with `type`, `table`, `record`, and `old_record` fields.
- Sync. `SupabaseService` keeps a local copy of everything in SwiftData, then pushes changes to Supabase and pulls the latest state on launch and on demand. Sync is bidirectional and offline-tolerant: changes made while offline are pushed when the connection returns.

## Push notifications

Push notifications are handled by two pieces:

1. `SupabaseService.handlePushTap(_:)` — turns an incoming notification into a route (event, or circle).
2. `CirclesListView.consumeRoute` — opens that route. A route for an event opens `EventDetailView` on the Circles tab; a circle-only route opens the circle. If the event hasn't synced to this device yet, it pulls once and retries. If it's still not there, the route is dropped.

Tapping a notification for an event you haven't answered shows the event page with the RSVP picker unanswered (nothing selected). Tapping a notification while the app is on another tab jumps to Circles first, then opens the event.

## Cleanup

- `SeedData.swift` was deleted in the December cleanup. It inserted demo circles, events, and messages into Xcode previews, but the app ships with an empty first launch and no demo content. `PreviewHelper` builds an empty in-memory container for Xcode previews — it doesn't run in the app and creates no test data.
- The project file is generated: after deleting a file, run `python3 tools/gen_pbxproj.py` to regenerate `Circle.xcodeproj/project.pbxproj` — never hand-edit it.

## First launch

First launch is empty: no demo circles, no demo events, no demo messages. The app asks you to sign in (Apple or Google) and then shows an empty Circles list with a "New circle" button. Everything in the app is created by real people — there is no seed data.

## Development

The app is built in Xcode with SwiftData. There's no local build script: open `Circle.xcodeproj` in Xcode and run it on a device or simulator. The project uses the SwiftData preview container (`PreviewHelper`) for previews.

To run the app locally, you need:

- A Supabase project (see `SupabaseClient.swift` for the URL and anon key)
- The Railway relay running and reachable
- A device or simulator with iOS 17 or later

To test push notifications, send a test notification from Profile → Notifications. The result should say `Devices: 1, delivered to Apple: 1 (production). Apple said: 200 OK`. If it says `0 devices`, the device token hasn't been uploaded — sign out and sign back in, then try again.
