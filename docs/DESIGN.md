# Streamside design principles

A native iOS app for river gages, modeled on Flighty: "it feels like an apple app with it's own leg work to make it specific to that use case."

Check new UI against this list before writing it, and again after. When a decision changes, change it here too.

**[U]** Jonathan said it, or approved it in a plan that spelled it out. **[I]** Inferred from work that shipped without objection, so it's easier to revisit.

## 1. Intent first

- **Decide what every tap does, and why, before building.** "These decisions are CRUCIAL for user empathy/emotional design." [U]
- **For every new screen, say what the map shows and which sheet stop applies.** "I expect this level of intentionality." [U]
- **Know what is on each page and why it's there.** [U]
- **Keep all map and sheet movement in `AppRouter`.** Views report what the person did. The router decides what follows. [I]

## 2. Sheets and scrolling

- **One map, with everything else in a sheet over it.** [U]
- **Three stops (`SheetStop`):** lowered 132 pt, middle 50%, large. [I]
- **Swiping content moves the sheet first. Content scrolls only once the sheet is fully up.** It's "more empathetic to the user's intentions", and applies to "all high level sheet views". [U]
- **Every sheet over the map uses the shared behavior in `SheetBehavior.swift`.** Never copy it. [U]
- **Pulling down from the top of the content lowers the sheet.** So no pull-to-refresh. [I]
- **Let content run off the bottom at 50%.** Hiding it made it "not clear that we can scroll". [U]
- **Give the lowered sheet its own short layout** (`isSheetCompact`). Tapping it raises it. [I]
- **Pick the opening stop by task:** something to read, middle; search, large; watching the map, lowered. [I]
- **Pages stay alive underneath,** so going back returns to the same scroll position. [I]
- **Sheet backgrounds are solid at every height.** "always primary color" [U]

- **Directions is the same indigo button on gage and parking pages** (`directionsBar`): just the icon, in a bottom toolbar, Liquid Glass where available. A full-width bar and an icon with text were both too much, and it doesn't go in the ••• menu. [U]

### A sheet over the sheet

- **Gages and waypoints open in one detail sheet that slides over the main one,** with the Directions toolbar. Fading a gage into the main sheet was tried and liked less, and so was sliding it up inside one sheet. [U]
- **There's never a third sheet.** A waypoint opened from a gage takes its place in the same sheet, and ✕ leads back to the gage. [U]
- **The sheet underneath comes back as it was:** page, scroll position and height. [U]
- **The lower sheet stays at half height while covered,** with its list in place, even when the top one goes to full height. Don't shrink it or make it invisible to hide it. It goes to the lowest stop only when the top one is left there, so it doesn't cover the map. [U]
- **Only the sheet on top presents reports, editors and questions** (`ModalsOverSheet`). iOS can't present from a covered one. [I]

## 3. Map movement

**The map moves when they choose something, and holds still when they're looking around.** [U]

- **The map shows what the sheet is talking about.** [I]
- **Their gesture always wins.** Touching the map ends any flight, and nothing moves until they choose again. [U]
- **Data refreshes and search never move the map.** [I]
- **Zoom straight in on what's already in view.** Near, glide there. Out of sight, go by way of a wider view: 60 km, then close. [I]
- **Fixed distances:** gage 6 km, parking 2 km, map layer 12 km. [I]
- **After they pan away, offer a way back.** Don't take them back. [I]
- **Panning from home lowers the sheet once.** If they raise it again, leave it. [I]

## 4. Switching between things on the map

| Action | Sheet | Map |
|---|---|---|
| Tap a pin or a gage | The detail sheet slides over the main one | Flies there |
| Tap another of the same kind | Stays at the height they left it; contents cross-fade | Glides there |
| Tap a waypoint while a gage is open | Same sheet, middle stop; contents cross-fade | Flies there |
| Tap a gage while a waypoint is open | Same sheet, middle stop; contents cross-fade | Flies there once, never back first |
| Tap empty map, My Gages or search underneath | Slides away | Holds still |
| Tap empty map, a gage underneath | Shows the gage again, at its earlier height | Returns to the gage's view, unless they've moved the map |
| Tap ✕ on a gage | Slides away | Frames all gages, or their own view if they had set one up |
| Tap ✕ on a gage opened from search | Slides away, showing the results again | Returns to the earlier view |
| Tap ✕ on a waypoint | Slides away, or shows the gage underneath | Returns to the earlier view, unless they've moved the map |
| Open a gage from a widget | The detail sheet slides over My Gages | Flies there |
| Several quick taps | Only the last counts | No queued flights |

- **When a page comes back into view, so does its place on the map.** The sheet and map are never about different places, unless they moved the map themselves. [U]
- **Choosing a pin never zooms them out** if they're already closer. [I]
- **Selection follows the router,** so the map and sheet can't disagree. [I]
- **Only a real tap opens or closes something.** MapKit changing its own selection never does. A double tap to zoom isn't a tap. [I]
- **Tapping the open pin brings them back to it:** raises its page and recenters it if they'd moved away. [I]
- **The open item always keeps its pin,** even when its layer is hidden or crowded out. [I]

### Pins don't flicker

"I don't really like how much different map elements flicker." [U]

- **Panning never swaps pins, and zooming in only adds them** (`StableGrid`). Never pick "the nearest N". [I]
- **Never remove a pin to change it.** Update it in place, so saving a gage or getting a new reading is seamless. [I]
- **Access areas with a warning have indigo and orange stripes.** Tapping one shows or hides its note on the map, with no sheet. Any map movement hides it at once. Never show notes automatically, since neighboring areas repeat the same one. [U]
- **Pins fade in once and fade out.** They're ready before an edge comes into view, and on the way during a flight. [I]
- **Never fade map shapes, and only add the ones nearby.** MapKit redraws them at every step, which made access areas take seconds to appear. [I]
- **Hide a little later than you show,** so nothing blinks at a zoom limit. [I]

## 5. Taps and going back

- **Looks predict results.** Colored cards and names open. Tinted rows switch in place. Plain text does nothing. [U]
- **Show the result where they're looking,** never "without scrolling back up" to see it. [U]
- **Going back undoes going in.** Things collapse to where they came from. [U]
- **The costlier the undo, the more deliberate the action.** Ask first only when something would be lost. [U]
- **Destructive actions live in the ••• menu,** not the toolbar. [U]
- **Rare housekeeping stays out of everyday controls.** Deleting a download is in My Gages ••• > Downloads, not the map menu. [U]
- **Edit widgets from the gage page header.** No widget controls on My Gages. Some people only use widgets. [U]

## 6. Gage page

- **Forecast and Report Card first, then the readings.** One Report Card per river, never one per metric. [U]
- **Then the big value, a single graph and a vertical metric list,** with nothing between them. [U]
- **Story cards are short rectangles with no graph.** [U]
- **Full graph: drag to scrub. Zoomed in: drag to scroll, touch and hold to scrub.** [I]

## 7. Report pages

- **Full-screen, in one hero color shared with the card it grows from** (`ReportTone`). [U]
- **Swiping down collapses it into its card,** and scrolling must never fight that. [U]
- **Graphs are there "to evidence the story".** Reference lines sit at their real value. [U]
- **Add life without detail:** slow bubbles, "a bit of color, local highs, lows". [U]
- **Leave out** years on record, "normal days" and, for now, weather. [U]

## 8. Color

- **Clear enough that there's no "need for any sort of key".** [U]
- **Conditions:** green normal, blue a little off, red extreme in either direction (`GageCondition.color`). [I]
- **The ruler's fill must "actually mean something":** empty is today's record low, the notch is typical, full is the record high. [U]
- **Condition colors mean nothing else, anywhere.** Forecast is purple. Map layers and Directions are indigo. [I]
- **Orange is a caution:** an old reading, or a permit they may need. [I]

## 9. Loading and transitions

- **Respond at once, then show loading.** "optimistically" [U]
- **Load in parallel and show the page once, complete,** behind a placeholder shaped like it. Stages are "too jarring". [U]
- **People should "never have to think about refreshing".** [U]
- **Say nothing when optional data is missing.** [U]
- **Cross-fade page changes** (0.35 s smooth). [I]

## 10. Emotion and motion

- **"Seriously" design "an emotional UI".** Name the feeling and the moment before drawing the screen. [U]
- **Emotion comes from the river and real data,** not decoration: water at today's level, access points that draw the state. [I]
- **One big moment per flow, then a calm ending** that leads to the next useful thing. [I]
- **One motion at a time.** Ambient motion is slow and faint. [I]
- **Respect Reduce Motion and Low Power Mode.** [I]
- **Haptics:** light on opening, tick on switching, success on finishing, nothing on closing. [I]

## 11. Type and copy

- **System fonts, Dynamic Type, semantic colors. Never serif.** "that's terrible" [U]
- **Header buttons align on the ✕'s center line.** [U]
- **44 pt touch targets, 20 pt side padding, monospaced digits.** [I]
- **No helper text:** no how-to captions, footers or explanatory subtitles. "never consider" it. [U]
- **Real labels are fine:** place, time, source, "New York only". [I]
- **Short names:** "Forecast", "Report Card". [U]

## Tried and rejected

| Tried | Why it went |
|---|---|
| Widget switcher or button on My Gages | "ridiculous" there |
| Colored header cut off in a partial sheet | Needs the full screen |
| Five-tick ruler, then condition text bubbles | Unclear; wanted a ruler with meaning |
| "Forecast →" as a label | "You shouldn't have to tell me" |
| Metric selector far from its value | The result was off screen |
| Horizontal metric pills; expandable rows | Wanted the single graph and big value back |
| Graphs on story cards | Cards should be shorter |
| Hiding cut-off content at 50% | Hid that the page scrolls |
| Chevron at the bottom of a gage page at 50%, to expand it | "that's bad" |
| New York lighting up on the map as layers download, with the map zooming out to watch | "a bit much". Now just a small progress capsule |
| Look Around card on the parking sheet | "get rid of the streetview stuff" |
| Moving Apple's map logo and legal link to follow the sheet | "I actually hate that" |
| Translucent sheet | Always the primary color |
| Customizable page layout | Replaced with one fixed page |
| My Fish: identifying fish in photos on the device | "the whole idea is fucked" |
| Tab bar in the main sheet | "get rid of the tab view for now", with only one tab to show |
| Separate screen for map layers | A layer belongs on the map; only tapping a spot opens a sheet |

## Still open

- **Condition colors:** the first idea was "blue good, green is exceedingly good, red bad. or something". The current mapping was explained but never explicitly confirmed.
- **"Refresh gages"** in the home menu sits awkwardly with never thinking about refreshing.
- **Saved places are hidden for now.** Their data is kept in `Profile.markers`, but nothing in the app shows or adds them. The old screens are in git (`PlaceViews.swift`, `CoordinateDetailView.swift`).
