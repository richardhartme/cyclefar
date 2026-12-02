# AGENTS.md — CycleFar Codex Implementation Instructions

## Mission

Build **CycleFar**, the V1 cycling training planner described in this repository. Favour correctness, deterministic behaviour and maintainable Rails code over cleverness.

## Read before coding

Read these files in order:

1. `docs/PRODUCT.md`
2. `docs/REQUIREMENTS.md`
3. `docs/TRAINING_ENGINE.md`
4. `docs/DATA_MODEL.md`
5. `docs/ARCHITECTURE.md`
6. `docs/UX.md`
7. `docs/INTERVALS_ICU.md`
8. `docs/GARMIN_CONNECT.md` when touching activities or Garmin import

If documents appear to conflict, use this precedence:

1. `REQUIREMENTS.md`
2. `TRAINING_ENGINE.md` for training behaviour
3. `PRODUCT.md`
4. `DATA_MODEL.md` / `ARCHITECTURE.md`
5. `UX.md`

Do not silently invent major product behaviour. If a small implementation detail is unspecified, choose the simplest conventional Rails solution and record the decision in code comments only when it is non-obvious.

## Product identity

- User-facing product name: **CycleFar**.
- Rails application/project name: `cycle_far`; Ruby application module: `CycleFar`.
- The application is live at `cyclefar.com`, deployed with Kamal (`config/deploy.yml`). Keep deployment configuration, secrets and host details out of the repository; read them from the environment.
- Keep the CycleFar brand out of core model/table names. Use domain names such as `TrainingPlan` and `PlannedWorkout`.
- For integration ownership identifiers, use a stable `cyclefar-` namespace.

## Stack

Use:

- Ruby 4.0.6 initially; currently pinned to 4.0.10 in `.ruby-version`, `Gemfile` and `Dockerfile`
- Rails 8.1.3.1 initially; currently pinned to 8.1.4.1 in `Gemfile` / `Gemfile.lock`
- PostgreSQL
- Hotwire/Turbo
- Stimulus
- Tailwind CSS
- RSpec
- FactoryBot

Useful test-only/support gems are allowed when justified, e.g.:

- `rspec-rails`
- `factory_bot_rails`
- `webmock` for Intervals.icu client specs
- `timecop` only if Rails time helpers are insufficient; prefer ActiveSupport time helpers first

Tailwind CSS is used with the daisyUI component plugin. Do not add React/Vue/Svelte, another CSS component framework, GraphQL, Sidekiq, Redis, Devise or an LLM SDK in V1.

## Rails conventions

- Prefer RESTful resources and explicit service objects.
- Keep controllers thin.
- Keep Active Record callbacks minimal; do not hide plan generation/replanning in callbacks.
- Avoid “god” models.
- Use database constraints/indexes in addition to model validations for important invariants.
- Use enums deliberately and test them.
- Use `date` for training schedule concepts.
- Use transactions for multi-record plan mutations.

## Training-engine rules

The engine is a first-class domain component.

- Training decisions must be deterministic.
- No random or time-dependent workout choice beyond explicit calendar date inputs, except the user-requested initial endurance profile selection (WKO-009). Save that selection; previews and regeneration with an explicit variation remain deterministic.
- Keep rule constants grouped under `Training::Rules` and `Planning::Rules`; engine classes use the `Training` and `Planning` namespaces without a version module.
- Do not bury percentages or progression thresholds across controllers/models.
- Pure calculations should be pure Ruby objects with fast unit specs.
- Persist `engine_version` on plans.
- Do not change V1 constants just to make a failing feature spec pass; fix the implementation or deliberately update the specification.

## Canonical workout representation

The Rails workout/step model is canonical.

Never make any of these the source of truth:

- Intervals.icu text
- rendered HTML
- SVG graph points
- absolute watt targets for future workouts

Canonical targets are percentages of FTP. Absolute watts are derived for future workouts and snapshotted on completion.

## Completed-workout immutability

Once a workout is completed:

- do not mutate structure;
- do not recalculate its historical watts when FTP changes;
- do not let replanning/schedule changes/time off rewrite it.

Write model/service specs proving this invariant before building later replanning features.

## UI guidance

- Desktop-first.
- Main screen after plan creation is the continuous calendar.
- Use Turbo Frames/Streams for modal and in-place updates.
- Use Stimulus only for interaction/presentation; training logic stays server-side.
- Workout mini graphs can be inline SVG.
- Prefer accessible native controls.
- No drag-and-drop in V1.
- No calendar filters in V1.

## Intervals.icu integration

- Keep HTTP code isolated under `IntervalsIcu`.
- Never make real network calls in specs.
- Never log API keys.
- Use stable CycleFar-owned `external_id` values prefixed with `cyclefar-`.
- The sync button reconciles only CycleFar-owned events.
- Never delete or overwrite unrelated calendar events.
- Verify the current external API contract while implementing the adapter; if it has changed, adapt the adapter rather than the domain model.

## Garmin Connect integration

Stage 1 of `docs/adr/0002-garmin-connect-activity-import.md`: manual, display-only import for the one `GARMIN_RIDER_EMAIL` rider.

- Keep HTTP code isolated under `GarminConnect::`.
- Keep the Personal API key and its token out of logs, exceptions and rendered output; hold the token in memory for one import only.
- Stub HTTP in specs, with redacted fixtures (GPS and personal data stripped).
- Keep import a foreground request the rider starts; completion stays manual.
- Leave the training engine untouched: activities feed no totals, load limits, feedback, proposals or statuses.
- `Activity` is rider-owned and links only to a completed workout of the same rider; writing an activity never writes its workout.

## Testing standard

Every behaviour in `REQUIREMENTS.md` with an ID should have meaningful automated coverage at the most appropriate level.

Priorities:

1. training-engine unit specs;
2. model invariant specs;
3. service/replanning specs;
4. Intervals.icu and Garmin Connect adapter specs;
5. request/system specs for critical user flows.

Critical system/request flows:

- create plan -> preview -> confirm -> calendar;
- open structured workout;
- shuffle/change/move;
- complete -> feedback -> adaptation proposal -> accept/reject;
- overdue -> missed resolution;
- change availability;
- add illness time off + return ramp;
- update FTP and verify completed/future behaviour;
- manual Intervals.icu sync with stubbed API;
- manual Garmin import with stubbed API -> auto-link / Choose ride / Ride found.

Avoid brittle tests that assert Tailwind class strings. Test semantic content/actions.

## Quality gates

Before declaring a milestone complete:

```bash
bundle exec rspec
bin/rails zeitwerk:check
```

Also run any configured lint/security tools if added to the project.

For training-engine work, add explicit specs for edge cases before moving to the next milestone.

## Seed/demo data

Provide a development seed path that can create a realistic sample plan for visual testing, but do not make production logic depend on seeds.

A useful sample:

- FTP 260 W
- Increase FTP
- Road
- 12 weeks
- Tue 60 min Intervals
- Thu 90 min Endurance
- Sat 60 min Intervals
- Sun 120 min Endurance
- 3 hard weeks / 1 recovery week

## Do not implement yet

Rails-generated authentication, self-registration and independent rider accounts have already been added. Do not extend them into coaches, teams, shared plans or social sign-in, or into:

- automatic ride imports or background polling (manual FIT upload and the rider-started Garmin import are allowed; see `docs/adr/0001-ride-file-upload-for-completed-workouts.md` and `docs/adr/0002-garmin-connect-activity-import.md`);
- Garmin Stage 2 (actual load in planning) and Stage 3 (per-activity insights), each awaiting its own ADR;
- Garmin for more than one rider per deployment, Garmin business tiers, webhooks, OAuth or workout push to Garmin;
- trainer control;
- notifications;
- mobile redesign;
- AI coaching;
- custom zones;
- multiple events/plans;
- activity/history analytics;
- drag-and-drop.

## Working style

Keep commits/changes small enough that the training rules can be reviewed independently from UI code.

## Agent skills

### Issue tracker

CycleFar work items live in GitHub Issues (`richardhartme/cyclefar`), managed with the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Use the five default triage labels. See `docs/agents/triage-labels.md`.

### Domain docs

Use a single-context glossary and ADR layout. See `docs/agents/domain.md`.
