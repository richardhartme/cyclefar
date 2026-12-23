# CycleFar Functional Requirements

Acceptance criteria for the application as built. Reference the IDs in RSpec descriptions and commits. Deliberately absent features are stated as such.

**Known gaps:** progression bias is stored globally, not per family (TRAINING_ENGINE.md §32), and live SMTP delivery has not been verified. Garmin Connect import ([§17](#17-garmin-connect)) is accepted in [ADR 0002](adr/0002-garmin-connect-activity-import.md); Stage 1 (enablement, the Settings key, the import, ride matching and calendar display) is built. The v1.1 workout library expansion is specified in [TRAINING_ENGINE.md](TRAINING_ENGINE.md) (§14.1, §15, §20) and WKO-002 / WKO-004 / WKO-009, and is partially built: per-subtype intensity variation key plumbing, `redistributed_recovery` retirement with legacy fallback, `engine_version = "v1.1"`, all five endurance profiles (`sustained`, `alternating`, `undulating`, `progressive`, `stepped_pyramid`), and structural archetypes for `tempo`, `sweet_spot`, and `threshold` are in place, while the non-standard archetypes for `vo2_max` and `over_under`, deterministic intensity archetype cycling, and uncompleted `redistributed_recovery` migration are not yet built (until then `vo2_max` and `over_under` declare only `standard`). See [ARCHITECTURE.md](ARCHITECTURE.md) for how each requirement is implemented.

## 0. Product identity

### BRD-001 CycleFar naming

The product is named **CycleFar**.

Acceptance criteria:

- User-facing application chrome and primary product references use `CycleFar`.
- The Rails application/project identifier is `cycle_far` and application module is `CycleFar`.
- The application is live at `cyclefar.com` (the TLS host in `config/deploy.yml`); server endpoints come from the deployment environment.
- Core domain model/table names remain brand-neutral.
- External ownership identifiers created by CycleFar, such as Intervals.icu `external_id`, use a stable `cyclefar-` namespace.

## 1. Settings

### SET-001 Current FTP

The application stores each rider's current FTP in their user-owned settings/profile record.

Acceptance criteria:

- FTP is required and must be a positive integer.
- Plan setup defaults its FTP field from Settings.
- Changing Settings FTP after a plan exists updates future planned workout wattage displays/exports.
- Completed workouts retain the FTP and watt targets that applied when they were completed.
- FTP changes are recorded in a lightweight FTP history table and displayed newest first in Settings.
- Riders may edit the watts/date or delete their own readings. The most recent `effective_on` date sets current FTP; the newest entry (highest ID) wins a same-date tie. Historical edits do not change current FTP unless they change which reading is newest.
- Deleting the newest reading falls back to the newest remaining reading. Retain at least one reading because FTP is required. A current-FTP change refreshes future metrics/targets without changing canonical percentages or completed snapshots.
- After any committed change to current FTP (new reading, edit, reorder or deletion fallback), refresh confirmed, eligible Intervals.icu exports in the foreground. No change in current watts, or an invalid mutation, makes no request. A remote failure keeps the FTP, history, local metrics and confirmed sync metadata, and shows Sync retry guidance.

### SET-002 Intervals.icu API key

Settings allow an optional Intervals.icu API key.

- Store it encrypted at rest using Active Record Encryption.
- Never log it.
- Display a masked value after save.
- The sync action must fail gracefully when the key is absent or rejected.

## 2. No-plan state

### PLN-001 Empty home

When there is no active plan, `/` shows four Monday–Sunday weeks starting on Monday of the previous week, with a clear `Create training plan` action. The no-plan calendar has no workout, time-off or weekly-summary controls.

## 3. Plan setup

### PLN-010 Single configuration page

Plan configuration is one long form, not a multi-step wizard.

Required fields:

- goal;
- start date;
- FTP;
- include Base phase?;
- progression mode;
- weekly availability.

For non-event goals:

- a single Plan length selector offers 1 month, 3 months, 6 months and Custom weeks. Custom whole weeks appears only when selected, with a visible four-week minimum; inactive duration values do not affect validation or dates.
- show the calculated end date using server-side calendar-month advances or inclusive whole weeks.
- do not request discipline; goal and phase determine automatic interval selection.
- resolve and persist an internal `road` discipline for new plans; missing, blank, invalid or stale non-event discipline input is ignored and cannot block preview/confirmation. It is not a rider-selected training input.

For event goal:

- event name required;
- event date required;
- event discipline required (fresh forms default to Road); event mode shows only this discipline selector, beside the event name/date;
- distance km optional;
- elevation metres optional;
- expected riding time optional; it influences the existing seven/fourteen-day taper rule.
- event date is at least 28 days after start; display this requirement beside the date. The plan runs from start through event date and ignores all inactive duration fields.
- hide duration controls in event mode and Target event fields in non-event mode. Inactive event values cannot affect non-event generation or block submission.
- group riding time, distance and elevation in a native “Additional event details (optional)” disclosure. Distance/elevation are calendar information.
- preserve entered draft values across goal, length and disclosure toggles, validation errors and Back to edit. Inactive controls are disabled for native validation and keyboard interaction; they remain draft data. Use native controls, persistent labels and accessible field errors.

Discipline rules:

- **New event plans:** the Event discipline is used for preview, the saved plan and event, and all later generation. It survives goal changes, validation errors and preview editing, is validated only in event mode, and an invalid choice is rejected. Never infer it from stale non-event input, including legacy drafts.
- **Non-event plans:** discipline is never asked for and defaults internally to Road (`Planning::Rules`). Goals, phases, broad Intervals, explicit intents, Endurance/Recovery, forecasts, weekly totals and load warnings must be identical whatever discipline is submitted or stored. Setup summaries, previews and calendar headers never show it.
- **Existing plans** keep their saved `TrainingPlan.discipline` for training, including legacy event plans whose event label differs. No backfill and no regeneration of existing or completed workouts. Changing discipline requires a new plan.

### PLN-011 Weekly availability

The rider configures a repeating Monday–Sunday template.

Each active day has:

- exact duration in minutes;
- session type (stored as workout intent).

Workout intent may be broad:

- Intervals
- Endurance
- Recovery

or specific:

- VO2 Max
- Threshold
- Sweet Spot
- Tempo
- Endurance
- Recovery

Days not configured are rest days and appear empty on the calendar.

The setup grid's final column is `Session type`, with the broad option `Intervals — chosen for your goal`. It explains that:

- broad Intervals uses goal/phase selection; explicit VO2 Max, Threshold, Sweet Spot and Tempo keep their type in normal weeks; Endurance and Recovery stay as chosen;
- recovery weeks and taper may shorten or replace sessions;
- goals never add training days or time.

Unselected days aren't validated; selected days keep the normal constraints. Each control has an accessible, weekday-specific name.

The app trusts the rider's choices, including back-to-back intensity days, but may display non-blocking warnings for risky schedules.

### PLN-012 Progression mode

The rider chooses either:

1. Continuous progression; or
2. Hard/recovery cycle, specifying the number of hard weeks before each recovery week.

- Continuous is labelled `Continuous progression — no scheduled recovery weeks`; the form never promises that every workout or week increases. It still allows event taper, feedback adjustments, manual recovery and time off.
- Hard weeks before recovery is shown and enabled only for the cycle choice, and must be a positive whole number. Continuous ignores it, but the entered value survives mode toggles, validation errors and Back to edit.
- Scheduled recovery weeks and event taper may shorten sessions or change their type.

### PLN-013 Preview

Submitting configuration first creates a preview, not a persisted active plan.

Before submission, a compact live configuration summary above Preview plan shows the active goal, start/end dates, event discipline and target event when applicable, enabled training-day count, normal weekly availability and recovery pattern. Event summaries state that taper and a day-before opener are included. Invalid or incomplete inputs show meaningful placeholders. The summary uses the same server-side configuration rules as preview, excludes inactive choices and does not persist a plan.

Preview shows:

- plan start/end;
- phase names and date ranges;
- weekly availability;
- recovery-week pattern;
- target event + taper where applicable;
- projected weekly duration/TSS progression.

The rider may go back and edit the configuration, then confirm to create the plan.

Show goal for every plan and discipline only for event plans. Never label the non-event internal Road default as a rider choice. Preview and confirmation share the active timing rules; Back to edit restores entered duration/event fields and the optional disclosure state without persisting a plan.

### PLN-014 One active plan

Only one active plan may exist per rider.

Major plan settings are immutable after confirmation:

- goal;
- discipline;
- event definition;
- phase structure choices.

To change these, the rider archives/deletes the active plan and creates another.

Archiving/deleting an active plan:

- removes all uncompleted future/planned workouts;
- keeps completed workouts and their parent archived plan records as history;
- does not expose a History screen in V1.
- removes the plan's tracked Intervals.icu calendar events and the rider's detached sync identities before local removal. If remote cleanup fails or its API key is missing, keep the active plan and metadata for an explicit retry. Unsynced plans need no API key. Other riders' events and local completed history remain untouched.

## 4. Plan structure

### PLN-020 Phases

Plans use named phases:

- Base (optional)
- Build
- Speciality
- Taper (event plans only)

The application calculates phase lengths automatically from total available duration. The rider does not configure phase lengths.

Setup explains that Include Base adds an initial foundation phase before Build and Speciality, shows the resulting sequence with or without Base, and includes Taper in the displayed sequence for event plans.

### PLN-021 Discipline specificity

Non-event Base, Build and Speciality broad Intervals use the deterministic goal/phase cycles in TRAINING_ENGINE.md §11, independently of stored discipline. Discipline does not change their power targets, progression, durations, phases or load rules.

For event plans, Event discipline selects broad Intervals cycles in Build/Speciality; Base uses the generic event cycle. Explicit weekly subtypes bypass automatic selection, subject to existing recovery/taper/time-off and load rules. Discipline never adds days or volume to the rider's schedule.

### PLN-022 Taper/event

Event plans automatically include a taper and a short opener workout shortly before the event. Taper/opener scheduling may override the normal weekly template.

The target event appears as a special calendar item showing:

- event name;
- distance when supplied;
- elevation when supplied;
- discipline;
- expected duration when supplied.

## 5. Calendar

### CAL-001 Continuous calendar

The home screen for an active plan is a continuous, vertically scrolling calendar of Monday–Sunday weeks spanning the entire plan. Do not paginate by month.

Month boundaries should be obvious but must not interrupt the continuous week layout.

### CAL-002 Workout cards

For structured workouts within the next 14 days, calendar cards show:

- generated descriptive name;
- workout type;
- duration;
- main interval summary;
- target power range(s);
- mini workout profile graph;
- planned TSS;
- planned IF;
- planned work.

For workouts beyond 14 days, show only:

- workout type;
- duration;
- phase;
- short purpose/description.

Do not show a detailed graph until the workout becomes structured.

### CAL-003 Phase/load display

Calendar visibly indicates phase boundaries and recovery weeks.

Each week displays totals for:

- planned duration;
- planned TSS;
- planned work.

The overall plan must make weekly planned load progression easy to see.

A full-width TSS chart above the calendar shows one bar per plan week, using the same totals as the weekly summaries and including empty weeks.

### CAL-004 Completed/overdue states

- Completed workouts remain visible with a clear completed indicator and the recorded RPE.
- A planned workout whose date is in the past remains visible and actionable as `Awaiting status`.
- It is not automatically marked missed.
- Workouts explicitly resolved as missed remain visible with a `Missed` indicator (see MIS-001); moving a workout keeps it planned on the destination date.

## 6. Rolling 14-day horizon

### GEN-001 Detail horizon

At all times, workouts whose dates fall in the next 14 calendar days should have generated structures.

- The rolling horizon is inclusive of today.
- When a new date enters the horizon, generate its structure automatically on a normal application request/job boundary.
- Do not silently regenerate already structured workouts merely because a day has passed.
- A changed FTP recalculates future target watts/metrics without changing the stored percentage-based structure.

## 7. Workout details/actions

### WKO-001 Detail view

Selecting a workout opens a detailed view (Turbo modal preferred) showing:

- name and purpose;
- phase/type/subtype;
- full interval breakdown;
- full profile graph;
- duration;
- FTP basis/current target watts;
- planned TSS, IF and work;
- concise reason the workout is in the plan.

Actions:

- Shuffle
- Change workout
- Move
- Mark completed
- Mark missed (for past/current workouts as appropriate)

### WKO-002 Generated names

Names are descriptive and structure-first, not fanciful, e.g. `Threshold 3x12`, `Threshold Broken 3x(2x6)`, `Tempo Surges 3x12`, `VO2 Max 5x4`, `VO2 Max 60/30s (3x5)`, `Over-Unders 1:1 3x12`, `Endurance 90 min`.

### WKO-009 Endurance profiles

New endurance workouts randomly select sustained, alternating low/high, undulating, progressive, or stepped-pyramid endurance profiles with equal probability. The selected profile is saved with the workout and remains stable when viewed again. All five fit the requested duration and keep their main sets within endurance power ranges. Forecasts remain deterministic using sustained.

### WKO-003 No step editing

The rider cannot manually edit individual interval steps in V1.

### WKO-004 Shuffle

Shuffle offers:

- Same
- Easier
- Harder
- Shorter
- Longer

Same:

- preserves subtype and duration;
- cycles deterministically through the subtype's declared structural archetypes/profiles;
- keeps estimated TSS within ±5% and IF within ±0.03 of `standard` for intensity subtypes.

Easier/Harder:

- affect only this workout;
- preserve subtype and exact duration;
- modify structure/progression level, not arbitrary wattage hacks;
- Easier strictly lowers both canonical estimated TSS and its displayed whole-number value; Harder strictly raises both;
- calculate the current and candidate load from canonical steps at the owning rider's current FTP; do not use stale stored metrics to choose the direction;
- for interval subtypes with a progression ladder, try the next lower/higher levels nearest first, preferring the workout's current archetype before trying other variations in declared order, skipping entries that move load in the wrong direction or leave displayed TSS unchanged; try variations at the current level after directional levels are exhausted;
- Endurance/Recovery have no progression level: evaluate their valid profiles at the same duration and keep `progression_level` unset;
- retain saved taper, reduced-load and return-to-training adjustments and progression ceilings; selection is deterministic and never cycles back to an unsuitable profile;
- when no suitable replacement exists, keep the workout, steps, metrics and generation context unchanged and explain the limit: `No lower-load option is available at this duration. Try Shorter or Change workout.` (Harder uses `higher-load` and `Longer`);
- do not offer replanning purely because of this manual harder/easier choice.

Shorter/Longer:

- change duration in 15-minute increments;
- minimum duration is 30 minutes;
- no maximum duration;
- may exceed the day's originally configured availability because this is an explicit rider choice.

### WKO-005 Change workout

The rider may choose a different workout type and/or duration.

The workout type selector includes an **Opener**. An opener uses the canonical 30–45 minute event-activation structure.

If this materially changes training load or changes between easy/intensity intent, show an optional `Replan upcoming workouts` proposal. The rider may dismiss it and keep the rest of the plan unchanged.

### WKO-006 Move

The rider may move a workout by opening it and choosing a new date. No drag-and-drop in V1.

V1 assumes one cycling workout per date. The date picker should prevent moving onto a date that already contains another cycling workout; the rider can move that workout first.

Ordinary and missed-workout Move apply the same rules: preserve eligible same-phase structures within seven days; regenerate across phases or by more than seven days using destination progression, preserving subtype and duration. Recheck destination weekly load and display applicable non-blocking warnings. Completed history remains immutable.

### WKO-007 Copy

The rider may copy a planned structured workout to another empty date inside the plan. The copy retains the source's canonical percentage-based step structure and is calculated using the rider's current FTP. Copying does not alter the source workout or replan the rest of the calendar.

Add, Copy, Move and missed Move share destination exclusions: reject dates outside the plan or its phases, occupied dates, time off (including both boundary dates) and the target-event date. Rejection leaves workouts, canonical steps and completed history unchanged.

### WKO-008 Add workout

An empty calendar date inside the plan links to an add-workout form. The rider chooses a workout type and duration; CycleFar generates its canonical structured workout using the current FTP. The date must not be occupied, a target-event date or within time off.

### WKO-010 Remove workout

The rider may remove a planned or missed workout from an active plan on a past, current or future date, including openers and outlines. Removal deletes its canonical steps, leaves the rest of the plan unchanged and updates calendar totals. Normal calendar refreshes do not recreate it; a later explicit replan may refill the date from availability. Completed workouts cannot be removed because their history is immutable. Retain any owned sync identity for cleanup on the next manual Intervals.icu sync.

## 8. Completion and feedback

### FBK-001 Manual completion

Completion is always manual in V1, including when a ride is found for the workout (GAR-009).

When marking completed, collect:

- RPE: integer 1–10;
- completion quality:
  - Completed as planned
  - Struggled but completed
  - Could not complete

After completion, freeze the workout as an immutable snapshot of:

- structure;
- FTP used;
- target watts;
- duration;
- TSS/IF/work estimates;
- submitted feedback.

### FBK-002 Adaptation proposal

Feedback may produce a proposed adaptation to the next 14 days.

- Show a concise before/after summary and reason.
- The rider accepts or rejects the entire proposal atomically.
- Do not silently apply it.
- Feedback and material-change proposals expire at their seven-day deadline. Reject stale, expired or unverifiable proposals atomically, with dismissal guidance and no workout or bias changes. Canonical edits, moves, relevant schedule/load changes and archived plans invalidate them; metrics-only FTP recalculation does not. Ownership remains through the plan.
- V1 does not need a persistent user-visible history of accepted/rejected proposals.

Repeated feedback may alter longer-term progression state used when later workouts are structured, without rewriting the long-term schedule unnecessarily.

### FBK-003 Late completion

A rider may mark an old awaiting-status workout completed at any later date.

Its feedback may trigger an adaptation proposal only if the next upcoming workout has not already been completed.

### FBK-004 Ridden activities

A ride is a rider-owned `Activity` that may link to one completed workout, showing what was actually ridden against the plan. It comes from a FIT file the rider uploads, or from a Garmin Connect import (GAR-003). See [ADR 0001](adr/0001-ride-file-upload-for-completed-workouts.md) and [ADR 0002](adr/0002-garmin-connect-activity-import.md).

- **Ownership.** An activity belongs to its rider, not to a workout or plan, and survives plan archival or deletion. Archived plans keep their completed workouts' links.
- **Links.** An activity links to at most one workout and a workout has at most one activity. A link points only at a completed workout of the same rider. The database enforces all three. The link records whether it was made automatically or by the rider.
- **Upload.** Any rider may upload one FIT file to a completed workout in the active plan. It creates a linked activity with source `upload` and sport `cycling`. Accept FIT activity files up to 10 MB with a valid header, signature and checksum. Reject anything else with a readable message and store nothing. Uploading again replaces the file and figures. Removing deletes the activity and its file. Uploading to a workout that already has a Garmin ride linked is rejected with `Unlink the Garmin ride first.`; uploads that match an existing activity follow GAR-005.
- **Figures.** For cycling, calculate moving and elapsed time, average power, NP, IF, TSS, work and average heart rate from the stored file, using the planned NP convention (30-second rolling window, growing for the first 29 samples). Speeds below 0.5 m/s and recording gaps over 10 seconds do not count as moving.
  - A linked ride uses the workout's frozen completion FTP.
  - An unlinked ride uses the FTP in force on its local date: the newest FTP reading on or before it (highest ID on a tie), or the earliest reading for a ride before the first.
  - Recalculate on link, unlink and relink, and when FTP history changes the reading that applies.
- A file without power data still attaches: show duration and heart rate, with `No power data` in place of power figures. Heart-rate-based TSS is not provided.
- Show planned against ridden figures on the workout detail and ridden TSS on the completed calendar card. Warn, without blocking, when the ride's local start date differs from the scheduled date.
- Keep the original file so figures can be recalculated.
- **Relinking.** A ride may move from one completed workout to another in one transaction (GAR-008).
- Ridden figures are display only: they do not change weekly totals, load limits, feedback evaluation or adaptation proposals (GAR-013).
- The completed workout's structure, snapshot, metrics and feedback never change through upload, link, unlink, relink or recalculation.
- Activity import from Intervals.icu or Strava is not provided.

## 9. Missed workouts

### MIS-001 Resolution choices

When the rider marks a workout missed, offer:

1. Leave the remaining plan unchanged;
2. Move this workout to another suitable empty date;
3. Replan upcoming workouts.

`Replan upcoming workouts` changes only the near-term block (normally next 7–14 days), respecting fixed rider availability/intensity-day intent.

Workouts resolved by leaving the plan unchanged or replanning are retained on the calendar with a `Missed` status. A moved workout remains planned on its new date.

## 10. Schedule changes

### SCH-001 Availability changes

After plan creation, weekly availability can be changed:

- for one specific calendar week; or
- from a chosen date onward.

The app replans affected future prescriptions around the revised template. Past and completed workouts are not changed.

The change form is prefilled with the configured schedule for the chosen week, and may be opened for a specific date within the plan (for example from a load warning).

## 11. Time off

### OFF-001 Planned time off

The rider can add a time-off period with:

- start date;
- end date;
- reason: Holiday / Illness / Recovery / Event / Other.
- optional name, such as `France` for a Holiday.

The plan removes/avoids workouts during that period and replans around it.

For Illness or Recovery, the rider additionally chooses the duration of an easier return-to-training period. The engine ramps intensity/load back toward the normal plan across that user-selected period. Holiday, Event and Other time off resume without a return ramp.

## 12. FTP assessments

### FTP-001 No scheduled assessments

CycleFar does not schedule FTP tests or replace training sessions with assessments.

- Preview, creation and replanning keep normal training prescriptions on configured workout dates.
- Preview and calendar show no FTP-test items or assessment actions.
- Riders update FTP manually in Settings; SET-001 applies.

## 13. Training load control

### LOAD-001 Planned metrics

Structured planned workouts calculate estimated:

- Normalized Power;
- Intensity Factor;
- TSS;
- total work in kJ.

The calendar may omit NP, but the metrics service may retain it internally.

### LOAD-002 Weekly progression cap

The engine controls the rate of planned TSS increase between comparable hard weeks using a fixed V1 default; the rider does not choose conservative/standard/aggressive modes.

Recovery and taper weeks are deliberate load reductions and should not be treated as the baseline for the subsequent hard-week increase cap.

When a week still exceeds the cap after the ordered reductions, show a non-blocking warning that identifies the affected weeks and their projected and target TSS, and links to edit that week's availability or view it in the calendar. The rider may keep the schedule.

## 14. Intervals.icu

### ICU-001 Manual sync

A `Sync to Intervals.icu` button syncs all upcoming planned structured workouts.

- Include today and any already structured future workout, even beyond the automatic 14-day detail horizon; do not generate outlines during sync. There is no count cap or configurable sync count.
- Exclude past, completed, missed and outline workouts, target-event dates and inclusive time-off dates. Include regular workouts and openers.
- No automatic background syncing in V1.
- A current-FTP change automatically refreshes only confirmed exports that are still eligible. That path never exports unsynced or uncertain workouts, generates outlines or deletes stale events; it makes no request (and needs no key) when there is nothing to refresh. First export and full reconciliation stay manual.
- API-key auth only.
- Use stable `external_id` values so repeated syncs upsert rather than duplicate.
- If one of the previously synced workouts is no longer in the eligible calendar set because it was moved/deleted/replanned or marked missed/completed, remove or update the corresponding app-owned Intervals.icu calendar event as appropriate. Preserve activity history and immutable local completed workouts.
- Never delete unrelated Intervals.icu calendar events.

See [INTERVALS_ICU.md](INTERVALS_ICU.md).

## 15. Units and dates

- Distance: kilometres.
- Elevation: metres.
- Calendar week: Monday–Sunday.
- Workout scheduling: date only; no preferred time-of-day feature.
- Store date concepts as Rails `date` where possible to avoid timezone drift.

## 16. Independent riders

These are the acceptance criteria for independent riders. Preserve deterministic training rules and completed-workout immutability. There is one rider per `User`, with no coach or shared-plan permissions.

### USR-001 Account registration and authentication

- The public homepage offers Sign In and Register. A new rider can create an account with an email address and confirmed password, is signed in, and sees their private calendar. A signed-in rider cannot create another account through the registration form.
- An authorized operator can also provision or invite an independent rider account. The rider signs in with the existing email/password session flow, can sign out through a visible control, and can receive a working password-reset email without account enumeration.
- Do not expose Google/social sign-in, coach, team or shared-plan flows in this release.

Automated coverage target: public-home and registration request specs, plus authentication/provisioning specs for a second rider, sign-out and draft clearing, password-reset delivery with mail stubbed, old-session invalidation and indistinguishable reset-request responses.

### USR-002 One owned rider profile and FTP history

- Each `User` can have at most one `RiderProfile`; first Settings save establishes it when the rider supplies the required FTP. Thereafter that rider has one profile. Its encrypted Intervals.icu API key and all `FtpReading` rows belong to that rider through the profile.
- A unique, required `rider_profiles.user_id` foreign key enforces at most one profile per user; concurrent first Settings saves must establish only one profile safely.
- Updating FTP recalculates only that user's future plan metrics and watts. Both users' completed workout snapshots remain immutable.

Automated coverage target: model/database uniqueness and foreign-key specs, concurrent first-profile creation, two-user Settings/FTP service and request specs, and completed-history regression specs.

### USR-003 One active plan per user and archived history

- Each `TrainingPlan` belongs to one `User`. Each user may have at most one active plan and any number of archived plans; another user's active plan does not block plan creation.
- A unique partial index on `training_plans.user_id` where `status = 'active'` sits alongside a required user foreign key. Archive retains completed workouts and their parent plan as private history; uncompleted future prescriptions follow the existing archive policy. No separate History screen is required.
- Target events, phases, availability, workouts, time off and adaptation proposals inherit ownership through their plan. FTP readings inherit it through the profile. Completed records remain immutable.

Automated coverage target: two-user and concurrent plan-creation model/database specs, archive/history service specs, and request specs proving each user's calendar and plan actions see only their own records.

### USR-004 Owner-scoped reads and mutations

- Resolve the active plan and profile from the authenticated `Current.user`. Resolve every workout, proposal and time-off identifier through that user's owned plan, including detail, editing, completion, missed resolution, availability and archive actions.
- A valid ID owned by another user must neither disclose data nor mutate it. Missing and foreign IDs receive the same not-found response. Domain services receive an explicit owned plan or profile; pure training calculations remain independent of `Current.user`.

Automated coverage target: two-user request matrix for every training read and mutation route, guessed-ID/not-found equivalence, and service specs proving cross-user inputs cannot recalculate or mutate another rider's records.

### USR-005 Same-browser preview isolation

- Bind the session-backed plan preview draft to the authenticated user or clear it when the account changes. Another user signing in with the same browser cannot view, edit or confirm the prior user's draft. A stale draft cannot create a plan for the wrong user.
- Preserve preview, Back to edit and confirmation for the same user.

Automated coverage target: request specs for A sign-out/B sign-in in one browser, stale draft confirmation rejection, and the same-user preview/edit/confirm flow.

### USR-006 Owner-scoped Intervals.icu sync

- Use the signed-in rider's own profile/API key, active plan and sync records for full-calendar selection and reconciliation. `IntervalsIcuSync` has a required `user_id` so a record remains attributable after its workout is deleted.
- Keep stable `cyclefar-workout-<planned_workout.id>` external IDs. A rider's sync may upsert or delete only that rider's CycleFar-owned remote events, including detached stale records; it must never inspect another rider's key or sync records. Preserve retry-safe partial-failure behavior.
- FTP-triggered refresh uses the same owner boundary, confirmed upload handling and advisory lock as manual sync/removal. Commit FTP/history/future metrics before HTTP, release database row locks, and serialize uploads so queued manual sync/FTP changes use current committed FTP. Plan deletion cannot be followed by recreation of its events.

Automated coverage target: stubbed HTTP two-user adapter/service specs with distinct keys, eligible calendar sets and stale/detached records; repeat-sync and partial-failure specs; assertions that the other user's remote events are untouched.

### USR-008 Two-user isolation

- Owner schema, controller and service scoping, preview isolation, sync scoping and provisioning must work together. Verify Settings, calendar, plan creation/archive, workout actions, feedback/adaptation, missed workouts, schedule/time off, FTP lifecycle, archived history and Intervals.icu sync with two users.

Automated coverage target: end-to-end two-user regression matrix with foreign-ID attempts, full RSpec suite, Zeitwerk check and configured lint/security checks.

## 17. Garmin Connect

Stage 1 of Garmin import: pull the rider's activities into the calendar and link rides to completed workouts. Display only. See [ADR 0002](adr/0002-garmin-connect-activity-import.md) and [GARMIN_CONNECT.md](GARMIN_CONNECT.md). GAR-001 to GAR-013 are built.

### GAR-001 Garmin enablement

- Garmin features exist only for the one user whose email matches the `GARMIN_RIDER_EMAIL` environment variable.
- When the variable is unset or doesn't match, no Garmin UI is shown, and Garmin routes return the same 404 as a missing record.
- FIT upload (FBK-004) stays available to every rider.

### GAR-002 Personal API key

Settings, for the Garmin rider only, take an optional Garmin Connect Personal API key and its expiry date.

- Store the key encrypted with Active Record Encryption. Never log it, echo it or show it after saving; show it masked.
- Garmin doesn't return the key's expiry, so the rider enters the date.
- Warn in Settings and next to the import button when the expiry is 14 days or fewer away, and once it has passed.
- Clearing the key hides the import button and keeps imported activities.
- Each import exchanges the key for a short-lived token held in memory only, never stored.

### GAR-003 Manual import and window

An `Import from Garmin` button sits in the calendar header next to `Sync to Intervals.icu`. It is shown only to the Garmin rider, with an active plan and a saved key.

- The import runs in the foreground request. There is no background or scheduled import.
- **Window:** the active plan's first import runs from its start date to today. Later imports run from 7 days before the last successful import to today, never before the active plan's start. Store the last import time on the rider. Nothing is imported before the plan starts.
- Upsert activities by Garmin activity id. Download the original file only for cycling activities without one; never download a stored file again. If a download or parse fails, keep the activity without a file and try again next time.
- Activities outside the window are never touched.
- A flash reports `Imported N, updated N, removed N.` A failure keeps what was already committed, is safe to re-run and shows readable guidance for a bad or expired key, rate limiting and Garmin being unavailable.
- An owner-scoped lock stops two imports racing. No database transaction is held across HTTP.

### GAR-004 Edited and deleted activities

- A changed Garmin summary refreshes the stored fields on the next import that covers its date.
- After a complete listing, a stored Garmin activity in the window that Garmin no longer returns is treated as deleted:
  - a Garmin-only activity is removed, with its link and file;
  - an activity merged with an upload (GAR-005) keeps its file and link and only loses its Garmin id and summary.
- A failed or partial listing deletes nothing.

### GAR-005 Duplicate rides

Two activities of the same rider whose UTC starts are within 60 seconds are the same ride, whichever arrives first.

- **Garmin after upload.** An imported Garmin activity matching an uploaded activity is merged into it. The upload gains the Garmin id, name, type and summary, and keeps its source, file and link.
- **Upload after Garmin.** An uploaded file matching an unlinked activity links that activity to the workout instead of creating a second record. The activity keeps its stored file, or takes the uploaded one if it has none, and the rider is told the existing ride was linked. If the matching activity is linked to another workout, the upload is rejected with guidance to use `Change ride`.
- **Replacing an upload.** The same match runs when a new file replaces the workout's uploaded ride. If the file matches another activity, the earlier upload and its file are deleted and the matching activity is linked instead, so one ride is never stored twice. A file matching the workout's own upload replaces it in place. A replacement matching a ride linked to another workout is rejected with guidance to remove this ride file and then use `Choose ride`.
- Activities more than 60 seconds apart stay separate.

### GAR-006 Sport mapping

- Each activity has a `sport`: `cycling`, `running`, `walking`, `strength`, `yoga`, `swimming`, `rowing` or `other`, plus the raw Garmin type key.
- An activity is `cycling` when its Garmin type's parent is cycling (`parentTypeId` 2) or the type itself is cycling. Road, indoor, virtual, gravel and MTB rides are all cycling.
- Indoor rowing (`indoor_rowing`) and on-water rowing (`rowing`) map to `rowing`.
- Unknown types map to `other`.
- Only cycling activities store a file, calculate ridden figures or take part in matching. Other sports show duration, distance and heart rate from the summary.

### GAR-007 Automatic linking

A completed workout with no link and exactly one unlinked cycling activity on its scheduled date is linked automatically, at two moments only:

- **on completion**, considering the unlinked cycling activities on that workout's date;
- **after an import**, considering only the activities that import created.

An activity the rider has unlinked is therefore never linked automatically again: it is not new to any later import, and its workout was already completed.

- Auto-link never replaces an existing link, whether chosen by the rider or made by uploading a file.
- Two rides on one day stay separate: with several candidates nothing is linked automatically.

### GAR-008 Choose ride and relinking

- For the Garmin rider, a completed workout with no link and none or several candidates shows `Choose ride`.
- The picker lists cycling activities within 3 days either side of the scheduled date, newest first: unlinked rides, plus rides linked to other completed workouts in the active plan, labelled with that workout's name and date. Rides linked to archived plans' workouts are not offered.
- Choosing a ride linked elsewhere asks for confirmation, then moves it in one transaction; the other workout is left without a ride.
- A workout with a Garmin ride linked offers `Change ride` and `Unlink`, not Upload (FBK-004).
- Any link can be removed. Removing an uploaded activity deletes it and its file (FBK-004); removing a Garmin link keeps the activity unlinked.
- Ridden figures recalculate on every change (FBK-004).

### GAR-009 Ride found

- A `planned` workout with an unlinked cycling activity on its date shows `Ride found — mark this workout completed?`.
- It opens the normal completion form (RPE and completion quality) with the newest such ride preselected. Completing the workout links the ride. The server accepts only an unlinked ride on the workout's date; if it can't be linked, nothing is completed.
- Nothing completes automatically, and the prompt never marks a workout missed.

### GAR-010 Calendar and activity detail

- Unlinked activities appear as compact secondary entries under the day's card, including on rest days. Each shows sport, name, duration and, when power is present, TSS.
- A linked ride appears only on its workout card, as ridden figures (FBK-004), never as a second entry.
- Only dates inside the active plan's calendar range show activities.
- Selecting an entry opens a read-only detail view. Cycling shows its ridden figures; other sports show duration, distance and heart rate. An unlinked ride says its figures use the FTP on the ride date.

### GAR-011 Source label

Every activity shows a plain source label: `Garmin Connect` for source `garmin` and `Uploaded FIT` for source `upload`. A merged upload keeps `Uploaded FIT`.

### GAR-012 Owner scoping

- Activities belong to one rider. Resolve every activity, link, picker and import action through `Current.user`; foreign and missing IDs get the same 404 (USR-004).
- An activity and a workout can be linked only when both belong to the same rider; the database enforces it.
- Garmin activity ids are unique per rider.
- Imports use only the Garmin rider's key and never read or change another rider's activities.

### GAR-013 No engine effect

In Stage 1, activities and ridden figures do not change:

- weekly totals or the TSS chart, which stay planned-only;
- load limits and warnings;
- feedback evaluation or adaptation proposals;
- missed-workout handling or workout statuses.

Load-aware planning (Stage 2) and per-activity insights (Stage 3) are not provided and need their own ADRs.
