# Prism

Hope Church's lighting app for the Mac. It replaces Lightkey for Sunday
services: one cue per part of the service, each with a colour and brightness
per group of lights and a fade time. Screens changes the cue as the service
moves.

## Using it

- **Saving:** every change saves by itself; there is no Save. The toolbar
  shows when it last saved. The show is also written to **Prism Show.json**
  on the Desktop each time, to back up or carry to another Mac: a Mac with
  no show of its own opens that file. macOS asks once to let Prism use the
  Desktop folder.

- **Power button:** whenever the lights are off (Blackout, or nothing up),
  a big power button covers the window, so anyone walking in can turn the
  lights on with one click; on is the Walk-in scene. With the lights on, the
  same button turns them off (it asks first if Screens sent a cue in the
  last 15 minutes). It says when the schedule next turns them on or off.
  **Scenes and Cues** (or Esc) closes it; the ⏻ toolbar button brings it
  back. It closes by itself when Screens sends a cue.
- **Schedule:** the calendar toolbar button (⇧⌘S). **Every week:** a scene
  at a time on chosen days; Blackout is off. A new Mac starts with Sundays
  on at 6:00 AM and off at 2:00 PM, and Monday to Thursday on at 8:00 AM and
  off at 4:00 PM, except Wednesday off at 10:00 PM (on is Walk-in). **One time:** a scene on a date; by
  default it replaces that day's weekly times, and "No change" just switches
  them off for the day (a holiday). Past dates are removed the day after.
  Prism must be open. When it opens, it makes the last change it missed
  while closed (up to a week back) instead of putting the old scene back,
  unless a scene went up after that change; never during service times
  (Sundays 5 AM–2 PM, Wednesdays 5–9 PM), when it puts the old scene back
  as before. **Wait while Screens is running**
  (on by default): a change that falls due within 15 minutes of a Screens
  cue waits until Screens has been quiet for 15 minutes, so a service that
  runs long isn't blacked out; the toolbar and the sheet show what's
  waiting, with Go Now and Skip. Saved in Schedule.json beside the show
  (not in Show.json, whose format Screens reads).
- **Go to a cue:** click ▶ next to it, or select it and press **Go** (⌘↩).
  The live cue is hard to miss: its row in the list is outlined in green
  with a pulsing LIVE tag, its header on the right turns green, and the
  toolbar always names it (click the name to show it). The right side
  switches to it whenever a cue goes up, from Screens or by hand; while
  you look at another cue, its header names the live one.
- **Change a cue:** select it, then set each group's colour and brightness.
  If the cue is live, the room changes as you drag.
- **Colour:** click a group's swatch for the church's colours, type a hex
  value (`#FF00E5`), or use More for the system colour picker. "Use on all
  SlimPARs" copies the colour to all three SlimPAR groups.
- **Colour from a picture:** Songs 1–5 and the countdown only. Drop a
  picture or a video on one of them, in the list or on its drop box. Other
  cues have no picture box and ignore drops. The SlimPARs take its
  strongest colour, and the colours found in it appear beside the picture;
  click another one to use it instead.
- **Songs match Screens:** while a matching cue is live, the SlimPARs take
  the colour of Screens' live background, and follow it when the slide or
  its media changes (Screens pushes each live change to Prism over its
  WebSocket, and Prism also checks every 2 seconds as a backup, or under a
  second apart if the push isn't available; the background is fetched only
  when it changes) (a motion background's frame
  included) at the levels the cue sets. A dark or black-and-white
  background leaves the cue's own colour up. It isn't saved into the cue, since
  next week's song has another background; **Keep This Colour** saves it. A SlimPAR
  colour you pick yourself on a matching cue (a swatch, a dropped picture,
  Keep This Colour) is yours to keep: matching switches off for that cue,
  so the colour is still there the next time it goes up instead of going
  back to Screens' background. The cue's **Match Screens' background**
  switch turns it on again.
  **Colours per group:** when a background has more than one clear
  colour (hues 30° or more apart, such as orange, pink and purple), each
  SlimPAR group can take one, every light in a group the same:
  with two, the Screen and Ceiling SlimPARs take the main colour and the
  Floor SlimPARs the other (blue and white: blue above, white below); with
  three, Screen, Ceiling and Floor take one each. A colour needs about 5% of
  the picture (white 10%) and has to look different from the others, so a
  logo or a few words don't count. **Settings › Songs › SlimPAR colours ›
  One colour for all** goes back to one colour on every SlimPAR; changing it
  re-colours the songs from the plan, and the live song at once.
  It's on for Songs 1–5 and the Countdown, and only those six can match
  (and only they show the "Screens' background" card): the walk-in,
  announcements, message, closing, walk-out, Communion, baptisms,
  Recognition, a Song 6 and Blackout keep their own colours. It needs
  Screens' access key in Settings, and the cue says so when it's missing;
  the switch on the "Screens' background" card turns it off or on, on the
  live cue at once. A new key or
  address in Settings is used at once too. Go on the song that's already up
  (or Screens sending its note again) keeps Screens' colour. Needs Screens'
  Local API (see below).
- **Background changes in the plan:** every 15 seconds (and soon after
  launch or a new key, and at once when Screens 0.45.61 or later pushes a
  change in the plan, including a Shepherd sync) Prism asks Screens which background each song and
  the countdown in the open plan starts on. When one has changed since the
  last look, that cue takes the new background's picture and colour, so it
  goes up matching instead of starting on the old one. A dark background
  updates the picture but leaves the colour. The live cue waits until it's
  done, so nothing changes mid-song. Settings › Songs shows the last check
  and has **Check Now**. Needs Screens with `GET /v1/lighting/backgrounds`;
  an older Screens gets "Update Screens…".
- **Fade:** how long the cue takes to come up from whatever was showing.
- **Blackout:** the moon button in the toolbar (⇧⌘B) turns everything off
  at once, with no fade.
- **Add Cue** starts a copy of the selected cue's look. Right-click a cue to
  duplicate or delete it, and drag cues to reorder them. Delete asks first
  and names the Screens note that will stop working; there's no undo. The
  live cue and Blackout can't be deleted.

The window is dark grey, lit by a gradient of the colours on in the room,
and fades with the lights. Settings › General switches to light.

The window stays on the display furthest right (Screens has the left).
When Prism opens, and when a display is plugged in, wakes or the two swap
places, it moves there once it has finished opening: filling that display
if it filled the old one, otherwise at the same size. Settings › General ›
Window turns this off.

Quitting while a cue is up asks first.

Lightkey must be closed while Prism runs. Two programs sending to the
same lights make them flicker between the two. If the app hears another
console on the network, an orange bar names it.

Opening the app sends nothing until a cue is fired, so it never blacks out
a room something else is lighting. After a restart it puts the cue that was
live straight back up, with no fade, so the room doesn't dip to black.

## Screens

Screens already sends a MIDI note when each plan item goes live: Walk-in 60,
Countdown 61, Song 1–5 62–66, Announcements 67, Message 68, Closing 69,
Walkout 70, Baptism 71, Communion 72. A row the church adds (Recognition)
gets 73. Prism uses the same notes, so in Screens:

1. Open **Settings › Integrations › Lightkey & MIDI**.
2. Choose **This Mac** if Prism runs on the Screens Mac. Otherwise
   choose **Another Mac** and enter the address and port from Prism's
   Settings › Screens.
3. Turn on **Change Lightkey scenes with the service**.
4. Use **Add Cue…** to add a **Recognition** row.
5. Prism listens on MIDI channel 16, Screens' default; Settings ›
   Screens › MIDI channel changes it. Notes on other channels are ignored,
   so a keyboard on the network can't fire Walk-in.

Screens sends a note only when a plan item goes live while presenting, not
when it's clicked in the plan. To check the link on its own, press **Send** on
a row of Screens' cue table: Prism should go to that cue. The status at the
top of Prism's window names the last cue Screens sent, or the channel Screens
is using if it isn't the one Prism listens on.

For songs to match their backgrounds, Prism reads the live
background from Screens' Local API (`GET /v1/show/frames/background`, in
Screens 0.28.0; Screens after 0.28.0 also skips a video's black opening):

1. In Screens: **Settings › Integrations › Remote & API**, turn it on.
2. **Manage Keys…**, create a **Watch** key named Prism.
3. In Prism: **Settings › Songs**, enter the
   Screens Mac (`127.0.0.1` on the same Mac, otherwise its address or
   `name.local`) and the key, and press **Check**. The key is kept in the
   keychain.

A cue's note shows beside it in the list. **Learn** sets it from the next
note that arrives (press Send on that row in Screens); it gives up after 30
seconds. Songs past Song 5 use the
Song 5 cue; Screens does that itself.

## Claude

Claude can run Prism: list and read cues, put one up, set colours,
brightness and fades, add, copy, move and delete cues, and turn following
Screens or sending to the lights on or off. Prism serves these as MCP tools
at `http://<this Mac>.local:6990/mcp`, behind a key.

1. In Prism: **Settings › Claude**, turn on **Let Claude control Prism**.
2. **Copy Setup Command**, and run it in Terminal on the Mac with Claude
   Code. It adds Prism for every folder (`--scope user`).
3. Ask Claude, e.g. "make the Song 2 SlimPARs purple at 70%".

The key is in the copied command; anyone with it can change the lights.
**New Key…** shuts out the old one. If the Mac's firewall is on, allow
Prism's incoming connections when macOS asks. Deleting a cue asks Claude
to check with you first, and the live cue and Blackout can't be deleted.

The tools are in `PrismTools.swift`; `MCPHost.swift` is the HTTP server.

## Updates

Prism checks GitHub Releases (`cowens-cmyk/prism`) at launch and every six
hours. A newer release shows in the Prism menu and Settings › General;
**Update** asks first (Later is the default), then downloads it, checks it's
signed by Hope Church's Developer ID, quits, swaps the app and reopens on the
cue that was up. Nothing installs by
itself.

**Install Previous Version…** (under Check for Updates in the Prism menu,
and Previous Version… in Settings › General) lists every older release on
GitHub, newest first, and installs the one picked the same way, after
asking. The show and settings stay. An automatic check afterwards only says
a newer one is out, so the older version stays until someone updates.
Every version is on GitHub. 0.1.0–0.2.1 came before updates, so the menu
doesn't offer them: installed by hand, they'd never update again. To release: bump `MARKETING_VERSION` in `project.yml`, commit, and
run `scripts/release-dmg.sh --publish`.

## The rig

From the Lightkey project "Hope NEW - FINAL", sent as sACN (E1.31) on
universes 1 and 2 at priority 150 (Lightkey's setting), multicast on every
network by default (Settings › Lights picks one network or adds unicast node
addresses).

| Group | Fixtures | Universe / address |
| --- | --- | --- |
| Screen SlimPARs | U1–U8, SlimPAR Pro H 12-ch (10% in the songs) | 1 / 90–185 |
| Ceiling SlimPARs | U9–U12 | 1 / 186–233 |
| Floor SlimPARs | U13–U16 | 1 / 234–281 |
| Pixel Stix | FX1 driver (7-ch) + P1–P16 (RGB) | 1 / 1–55 |
| Wall Wash | B1–B4, ProBar AR1.d | 1 / 60–83 |
| Blinders | BL1–BL4, ProBlind4, 1% in every cue but Blackout | 1 / 290–305 |
| Front Wash | DW1–DW6, ProWashPlus | 1 / 310–315 |
| Rear Wash | DW7–DW8 | 1 / 316–317 |
| Stage Spots | E1, E4, EVE E-50Z | 1 / 318, 327 |
| Floor Spots | E2, E3 | 1 / 321, 324 |
| House Lights | H36, H2–H35, COB Cannon Wash 5-ch, always warm white #FFFAC7 (cues set only the brightness) | 2 / 1–175 |

The patch is `Rig.hope` in `Packages/LightsCore/Sources/LightsCore/Rig.swift`.

## Building

```bash
swift test --package-path Packages/LightsCore
```

```bash
xcodegen generate && open Prism.xcodeproj
```

```bash
scripts/release-dmg.sh
```

On a Mac where Xcode is signed in to the team but has no Developer ID
certificate in the Keychain (the booth Mac), `scripts/release-cloud.sh
[--publish]` signs through Xcode's cloud signing instead (not notarized;
the updater checks the signature).

The DMG lands in `build/dist`. The icon is drawn by
`swift tools/make-icon.swift App/Assets.xcassets/AppIcon.appiconset`. It is signed with the church's Developer ID
and notarized when a `notarization-profile` keychain profile exists.

The starting show (`Packages/LightsCore/Sources/LightsCore/Resources/DefaultShow.json`)
is generated from the Lightkey project:

```bash
python3 -I tools/import-lightkey.py "Hope NEW - FINAL copy.lightkeyproj" > Packages/LightsCore/Sources/LightsCore/Resources/DefaultShow.json
```

The running show is saved in `~/Library/Application Support/Prism/`,
with `Show-previous.json` as it was when the app last opened. A show file
that won't read is set aside as `Show-unreadable-….json`, not overwritten.
