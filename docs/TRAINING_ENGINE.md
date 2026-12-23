# CycleFar Deterministic Training Engine — V1

## 1. Purpose

A pragmatic, deterministic V1 training engine for indoor ERG-mode cycling, written explicitly so it can be unit tested and revised. It combines established power-training conventions with product heuristics; it doesn't claim to be the one perfect plan. New plans persist `engine_version = "v1.1"` (existing plans retain their saved `"v1"` value for auditability) so later versions can change rules deliberately.

The application implements these rules except where noted below or in a section.

### Where the implementation differs

- Accepted progression bias is stored globally, not per family or subtype (§32), and does not drive subtype substitution (§11). Pattern detection itself uses the comparable family (§30).
- Openers record feedback but never drive progression adaptation, because no opener RPE band is defined.
- Ridden activities, whether uploaded or imported from Garmin Connect, are display only and never feed the engine (§26, [ADR 0002](adr/0002-garmin-connect-activity-import.md)).
- The v1.1 workout library expansion is partially built: `Training::Rules` uses `ENGINE_VERSION = "v1.1"`, declares per-subtype intensity variation key lists, retires `redistributed_recovery` from active `keys_for` lists with legacy fallback, implements all five endurance profiles in §15 (`sustained`, `alternating`, `undulating`, `progressive`, `stepped_pyramid`), and implements the structural archetypes (§14.1) for `tempo`, `sweet_spot`, and `threshold`. The non-standard archetypes for `vo2_max` and `over_under` (§14.1), deterministic intensity archetype cycling in §20, and the uncompleted `redistributed_recovery` data migration are not yet built; until implemented, `vo2_max` and `over_under` declare only `standard`.

Constants live in `Training::Rules` and `Planning::Rules`. See [ARCHITECTURE.md](ARCHITECTURE.md) for how each rule is implemented and [UX.md](UX.md) for presentation.

## 2. Non-negotiable engine constraints

1. No AI/LLM calls.
2. No randomness in plan-critical decisions except the explicitly requested initial endurance profile selection in section 15; persist that choice and keep forecasts deterministic.
3. Power prescriptions are ranges of FTP, not single watt targets.
4. Normal workouts are at least 30 minutes.
5. Generated structured workouts sum exactly to requested duration.
6. The rider's chosen workout-day intent is respected except for explicit recovery, taper and time-off/re-entry overrides.
7. The plan controls generated weekly load growth.
8. Manual rider overrides (Harder/Longer/etc.) may exceed normal generated-load rules because they are explicit choices; do not use the rider's manual override as evidence that future generated sessions should also be harder.
9. Completed workouts are immutable.
10. Any feedback-driven adaptation is proposed before application.

---

# Part A — Power model

## 3. Internal five-zone model

The rider does not see or customise these zones in V1.

| Zone | Name | FTP range |
|---|---|---:|
| Z1 | Recovery | <= 55% |
| Z2 | Endurance | 56–75% |
| Z3 | Tempo | 76–90% |
| Z4 | Threshold | 91–105% |
| Z5 | VO2 Max | 106–120% |

This is the first five bands of the commonly used FTP-based power-zone framework. V1 does not generate anaerobic/sprint prescriptions above 120% FTP.

### Sweet Spot

Sweet Spot is a workout subtype/intensity band, not a sixth zone:

- 88–94% FTP

It deliberately overlaps upper Tempo/lower Threshold.

### Default target bands used by generators

These are narrower execution bands inside the broader zones:

| Workout subtype | Default work target |
|---|---:|
| Recovery | 45–55% |
| Endurance | 60–72% |
| Tempo | 78–87% |
| Sweet Spot | 88–94% |
| Threshold | 95–102% |
| VO2 Max | 108–118% |
| Over-under “under” | 88–94% |
| Over-under “over” | 102–108% |

Do not generate >120% FTP in V1.

## 4. Watt display from ranges

For each future planned step:

```text
low_watts  = round(current_ftp * low_pct / 100)
high_watts = round(current_ftp * high_pct / 100)
```

The percentage range is canonical. Watt values are derived.

When FTP changes:

- planned/future step percentages stay unchanged;
- displayed/exported watts change automatically;
- planned work kJ changes;
- percentage-based IF/TSS normally remain essentially unchanged because FTP scales both numerator and denominator;
- completed workout watt snapshots never change.

---

# Part B — Plan construction

## 5. Plan duration

### Non-event plans

Presets:

- 1 month
- 3 months
- 6 months

Interpret presets as calendar-month advances from the chosen start date. A custom duration should be entered as whole weeks in V1.

Minimum custom duration: 4 weeks.

### Event plans

Plan runs from chosen start date through target event date.

Require event date to be at least 4 weeks after start date in V1. If the rider wants a shorter period later, that can be a future enhancement rather than inventing a compressed training model.

## 6. Plan weeks

Calendar weeks are Monday–Sunday.

A plan may start mid-week. The first partial calendar week is valid, but:

- do not use a partial first week as the reference for the weekly TSS growth cap;
- do not force extra workouts into earlier days to “make up” the partial week.

## 7. Phase allocation

Phases:

- Base — optional
- Build
- Speciality
- Taper — event only

Phase boundaries should align to Monday where practical, except plan start and event/taper end constraints.

### 7.1 Taper length first (event plans)

Choose taper duration before allocating other phases.

Default heuristic:

- expected event duration > 5 hours: 10–14 days, prefer 14 if plan length permits;
- expected duration 2–5 hours: 7–10 days, prefer 7;
- expected duration < 2 hours: 5–7 days, prefer 7;
- expected duration unknown: 7 days.

If the plan is too short to preserve at least one training week in every requested pre-taper phase, reduce taper to 7 days.

### 7.2 Allocate remaining time

If Base is included:

- Base: approximately 35% of remaining pre-taper training weeks
- Build: approximately 40%
- Speciality: approximately 25%

If Base is skipped:

- Build: approximately 60%
- Speciality: approximately 40%

Rounding rules:

1. Every included phase gets at least one calendar training week.
2. Allocate integer weeks using largest-remainder rounding.
3. Give leftover days caused by non-Monday boundaries to the adjacent phase that keeps boundaries closest to Mondays.
4. The final pre-taper day must connect directly to taper/event.

For non-event plans, use the same proportions without taper.

## 8. Recovery-week pattern

Recovery weeks are modifiers overlaying phases; they are not separate phases.

### Continuous progression

No pre-scheduled recovery-week cycle is inserted. Training still obeys weekly-load growth limits, and feedback/time-off can create easier periods.

### Hard/recovery cycle

If rider chooses `N` hard weeks before recovery:

- schedule N hard weeks;
- then one recovery week;
- repeat.

Alignment preference:

- if a planned recovery week naturally falls within one week of a Base→Build or Build→Speciality transition, align the recovery week immediately before the new phase when feasible;
- do not insert a recovery week inside the final taper.

This schedule is shared across preview, calendar and load checks. A nearby recovery can move by one calendar week to the last complete Monday–Sunday week before a transition. An alignment must leave at least one hard week between recoveries; the N-hard-week cycle resumes from the aligned week. Midweek phase boundaries use the preceding complete week. Continuous progression adds no scheduled recovery weeks.

### Recovery-week load target

Aim for approximately 55–70% of the most recent comparable hard week's planned TSS.

Recovery treatment may:

- replace intensity sessions with easier structured rides;
- reduce durations to roughly 60–80% of normal availability when required to achieve recovery load;
- preserve some easy riding continuity.

This is an explicit exception to the normal “exact configured duration” rule because the rider chose a recovery-week model and later confirmed that effective recovery should take priority.

Do not make a recovery ride hard merely to fill scheduled time.

## 9. Goal emphasis

Goal affects interval subtype selection, workout purpose and phase progression.

### General Fitness

Balanced aerobic development. Avoid over-specialising.

### Increase FTP

Bias toward Sweet Spot/Threshold with strategically placed VO2 Max work in Build/Speciality.

### Improve Endurance

Bias toward Endurance/Tempo/Sweet Spot and increasing fatigue resistance. Do not turn every interval day into VO2.

### Improve Climbing

Bias toward sustained Threshold, VO2 Max and over-under structures, especially later in the plan.

### Prepare for an Event

Base/Build are broadly developmental; Speciality is strongly discipline-specific.

## 10. Discipline emphasis

Discipline emphasis applies to **event plans only**. Event Base uses the generic event cycle; Event discipline selects the Build/Speciality broad Intervals cycles in §11. The descriptions below explain those cycles, not additional power, progression, duration or volume rules.

For General Fitness, Increase FTP, Improve Endurance and Improve Climbing, keep §11's goal/phase cycles independent of discipline. Explicit weekly subtypes bypass selection, subject to existing reduced-load and load-cap rules. Non-event setup omits discipline; new plans save an internal `road` compatibility default (`Planning::Rules::NON_EVENT_DISCIPLINE`) that never changes training, and existing plans keep their saved values. Non-event phase allocation, recovery, load limits, Endurance/Recovery and explicit intensity intents are likewise independent of discipline.

### Road

- sustained threshold;
- VO2 Max;
- over-unders/surging near threshold;
- balanced aerobic support.

### Gravel

- endurance durability;
- Sweet Spot/Tempo;
- sustained Threshold;
- some over-under work.

### MTB

- VO2 Max;
- repeated short aerobic-power intervals;
- over-under/repeated surge structures;
- enough endurance support to avoid becoming purely high intensity.

V1 deliberately avoids anaerobic/sprint >120% FTP even though real MTB training may include it.

### Ultra / Endurance

- Endurance;
- Tempo/Sweet Spot durability;
- sustained Threshold used sparingly;
- less VO2 emphasis than Road/MTB.

## 11. Broad Intervals subtype selection

When the rider explicitly chooses a specific subtype, use it (subject to recovery/taper/time-off overrides).

When the rider chooses broad `Intervals`, choose deterministically from these priority cycles.

Use a plan-level counter keyed by phase/goal or simply the ordinal number of broad interval prescriptions in that phase. Cycle through the list rather than choosing randomly.

### Base cycles

| Goal | Cycle |
|---|---|
| General Fitness | Sweet Spot → Tempo → Sweet Spot → Threshold |
| Increase FTP | Sweet Spot → Threshold → Sweet Spot → Threshold |
| Improve Endurance | Tempo → Sweet Spot → Tempo → Sweet Spot |
| Improve Climbing | Sweet Spot → Threshold → Tempo → Sweet Spot |
| Event | Sweet Spot → Tempo → Threshold → Sweet Spot |

Avoid VO2 as a routine Base choice in V1.

### Build cycles

| Goal | Cycle |
|---|---|
| General Fitness | Threshold → VO2 → Sweet Spot → Threshold |
| Increase FTP | Threshold → VO2 → Threshold → Sweet Spot |
| Improve Endurance | Sweet Spot → Threshold → Tempo → VO2 |
| Improve Climbing | Threshold → VO2 → Over-under → Threshold |
| Event | discipline cycle below |

Event Build cycles:

- Road: Threshold → VO2 → Sweet Spot → Threshold
- Gravel: Sweet Spot → Threshold → Tempo → VO2
- MTB: VO2 → Threshold → VO2 → Sweet Spot
- Ultra/Endurance: Sweet Spot → Threshold → Tempo → Sweet Spot

### Speciality cycles

For non-event goals:

- General Fitness: Threshold → VO2 → Sweet Spot → Tempo
- Increase FTP: Threshold → VO2 → Threshold → Over-under
- Improve Endurance: Sweet Spot → Tempo → Threshold → Sweet Spot
- Improve Climbing: Threshold → VO2 → Over-under → Threshold

For event plans, discipline takes priority:

New event configurations use the single Event discipline choice for the cycles below; preview and confirmation save the same discipline on the plan and target event Base remains generic, and explicit weekly subtypes still bypass automatic subtype selection. Existing plans continue using their saved plan discipline, even where a legacy event label differs.

- Road: Threshold → VO2 → Over-under → Threshold
- Gravel: Sweet Spot → Threshold → Tempo → Over-under
- MTB: VO2 → Over-under → VO2 → Threshold
- Ultra/Endurance: Tempo → Sweet Spot → Threshold → Tempo

### Feedback bias to selection

If repeated accepted feedback sets a negative intensity progression bias:

- broad Intervals may choose the next less demanding aerobic subtype in the cycle where appropriate (e.g. VO2 → Threshold, Threshold → Sweet Spot) for the next materialised workout;
- do not rewrite specific rider-selected VO2/Threshold days into a different subtype.

Positive bias increases progression level before changing subtype. Do not start adding extra VO2 days.

---

# Part C — Progression

## 12. Progression levels

Each structured intensity subtype has levels 1–7. Level is primarily based on position inside the current phase, then adjusted by feedback/recovery/load-cap constraints.

The ladders belong to Tempo, Sweet Spot, Threshold, VO2 Max and Over-under. Endurance and Recovery use aerobic profiles and have no progression level (`nil` on the generated definition and structured workout). A level identifies a subtype's interval structure, not a TSS ranking: changing repetitions, recovery and duration fitting can make adjacent levels non-monotonic in total load. Manual Easier/Harder therefore checks generated TSS as described in section 21.

Base target levels by phase:

- Base: 1 → 4 across the phase
- Build: 3 → 6
- Speciality: 4 → 7

Compute phase fraction `f` from 0.0 to 1.0 using workout date inside the phase, then map evenly onto the phase's level range.

Example:

```text
level = min_level + floor(f * (max_level - min_level + 1))
clamp to min_level..max_level
```

Then apply accepted progression bias `-2..+2` and clamp 1..7.

### Recovery week

Cap intensity-workout replacement level at 1 and normally replace it with Recovery/Endurance rather than performing the nominal hard subtype.

### Return from illness/recovery

See section 39; cap progression during the re-entry period.

### TSS cap

If the planned week would violate load growth, lower generated progression levels until compliant before considering any other generated-load reduction.

## 13. Intensity progression philosophy

Progress primarily by increasing sustainable time-in-zone and/or reducing recovery, not by continuously pushing FTP percentage upward.

This is important for ERG workouts: a level increase should usually make the session more demanding through structure while preserving the intended physiological target.

## 14. Template ladders

These are canonical main-set families. The exact-duration fitter surrounds them with appropriate warm-up/cool-down/easy filler.

The generator may choose a lower ladder entry when duration cannot safely fit the nominal level.

### Tempo ladder (78–87% FTP)

1. 2 x 10 min, 4 min easy
2. 2 x 15 min, 4 min easy
3. 3 x 12 min, 4 min easy
4. 2 x 20 min, 5 min easy
5. 3 x 15 min, 4 min easy
6. 2 x 25 min, 5 min easy
7. 3 x 20 min, 5 min easy

### Sweet Spot ladder (88–94% FTP)

1. 3 x 8 min, 4 min easy
2. 3 x 10 min, 4 min easy
3. 3 x 12 min, 4 min easy
4. 2 x 20 min, 5 min easy
5. 3 x 15 min, 5 min easy
6. 2 x 25 min, 5 min easy
7. 3 x 20 min, 5 min easy

### Threshold ladder (95–102% FTP)

1. 4 x 6 min, 4 min easy
2. 3 x 8 min, 4 min easy
3. 4 x 8 min, 4 min easy
4. 3 x 10 min, 5 min easy
5. 3 x 12 min, 5 min easy
6. 2 x 20 min, 6 min easy
7. 3 x 15 min, 5 min easy

For the upper levels, bias targets toward 95–100% before increasing target percentage. Do not make level 7 simply “102% for longer”.

### VO2 Max ladder (108–118% FTP)

1. 5 x 2 min, 3 min easy
2. 6 x 2 min, 3 min easy
3. 5 x 3 min, 3 min easy
4. 6 x 3 min, 3 min easy
5. 5 x 4 min, 4 min easy
6. 4 x 5 min, 5 min easy
7. 5 x 5 min, 5 min easy

Target selection inside 108–118% should consider interval length:

- 2 min: 112–118%
- 3 min: 110–116%
- 4 min: 108–114%
- 5 min: 106–112%, but stay within the V1 VO2 intent and avoid making completion impossible merely to hit a zone label.

It is acceptable for the lower bound of 5-minute work to touch 106% because that matches the broader Z5 boundary.

### Over-under ladder

Represent each work block as repeating under/over segments, e.g. 2 minutes under + 1 minute over.

1. 2 x 9 min (2m under / 1m over x3), 5m easy
2. 3 x 9 min, 5m easy
3. 2 x 12 min (3m under / 1m over x3), 5m easy
4. 3 x 12 min, 5m easy
5. 2 x 16 min, 6m easy
6. 3 x 15 min, 6m easy
7. 2 x 20 min, 7m easy

Under: 88–94%.
Over: 102–108%.

### 14.1 Structural archetypes (v1.1)

Each intensity subtype defines 3–4 deterministic structural archetypes (`variation_key` values) anchored to its 7-level ladder and short main-set fallback (`SHORT_MAIN_SETS`). Archetypes are original CycleFar procedural definitions informed by established cycling-training protocols and audited against open cycling workout libraries, keeping every step `>= 30s`, every target `<= 120%` FTP, and total main-set duration aligned to `standard` (exact, or 30 seconds shorter on half-minute micro-interval sets) so `ExactDurationFitter` makes consistent level-fit decisions across durations.

Every non-standard archetype is calibrated across levels 1–7 and integer durations 30–120 minutes to stay within `±5%` TSS and `±0.03` IF of `standard` at the same duration, and must support `load_adjustments` (`lower_targets`, `main_set_factor`, `return_target_band`, `easy_filler`).

Declared per-subtype variation keys (in cycling and `Same`-shuffle order):

| Subtype | Variation keys |
|---|---|
| `tempo` | `standard`, `surges`, `broken`, `pyramid` |
| `sweet_spot` | `standard`, `bursts`, `progressive`, `broken` |
| `threshold` | `standard`, `broken`, `progressive`, `pyramid` |
| `vo2_max` | `standard`, `micro_intervals`, `hard_start`, `descending` |
| `over_under` | `standard`, `tight`, `ramped` |

#### Tempo archetypes (`tempo`)

- **`standard`**: steady blocks from the Tempo ladder (`78–87%`).
- **`surges`**: same repetitions, block minutes and inter-block recovery as `standard`. Each work block repeats a 4-minute cycle when block minutes are divisible by 4 (`8, 12, 20`) or a 5-minute cycle otherwise (`10, 15, 25`): `(cycle - 30s)` `Tempo base` at `76–84%` followed by `30s` `Tempo surge` at `94–100%` (both `group_key: "main"`). Applies to `SHORT_MAIN_SETS` (`2x8`, 4-minute cycle) identically.
- **`broken`**: splits each `standard` work block into two equal `Tempo` halves (`mins * 30s` each) separated by a `60s` `Brief recovery float` (`50–60%`, `group_key: "recovery"`). Reduces inter-set recovery equally so total recovery time equals `standard`: `inter_rec_s = ((reps - 1) * rec * 60 - reps * 60) / (reps - 1)` (yields `2m` on short/L1/L2, `2.5m` on L3/L5, `3m` on L4/L6, `3.5m` on L7).
- **`pyramid`**: symmetric 3-block duration pyramid at `78–87%` with exact same total work and total main-set duration as `standard`:

| Level | Blocks (min) | Recovery between blocks | Main-set total |
|---|---:|---:|---:|
| Short | 5-6-5 | 2 min | 20 min |
| 1 | 6-8-6 | 2 min | 24 min |
| 2 | 8-14-8 | 2 min | 34 min |
| 3 | 9-18-9 | 4 min | 44 min |
| 4 | 10-20-10 | 2.5 min | 45 min |
| 5 | 12-21-12 | 4 min | 53 min |
| 6 | 12-26-12 | 2.5 min | 55 min |
| 7 | 15-30-15 | 5 min | 70 min |

#### Sweet Spot archetypes (`sweet_spot`)

- **`standard`**: steady blocks from the Sweet Spot ladder (`88–94%`).
- **`bursts`**: same repetitions, block minutes and inter-block recovery as `standard`. Uses a 4-minute cycle when block minutes are divisible by 4 (`8, 12, 20`) or a 5-minute cycle otherwise (`10, 15, 25`): `(cycle - 30s)` `Sweet Spot base` at `86–92%` followed by `30s` `Threshold burst` at `99–105%` (both `group_key: "main"`). Applies to `SHORT_MAIN_SETS` (`2x8`) identically.
- **`progressive`**: same repetitions, block minutes and inter-block recovery as `standard`. Each block is a single `ramp` step (`Progressive Sweet Spot`, `group_key: "main"`) rising from `86–90%` to `92–96%`. Applies to `SHORT_MAIN_SETS` identically.
- **`broken`**: splits each `standard` work block into two equal `Sweet Spot` halves (`88–94%`) with a `60s` `Brief recovery float` (`50–60%`), reducing inter-set recovery equally so total main-set duration matches `standard` (`2m` on short, `2.5m` on L1–L3, `3m` on L4/L6, `3.5m` on L5/L7).

#### Threshold archetypes (`threshold`)

- **`standard`**: steady blocks from the Threshold ladder (`95–102%` on short and L1–L4; `95–100%` on L5–L7).
- **`broken`**: splits each `standard` work block into two equal `Threshold` halves (same level-appropriate target band) with a `Brief recovery float` (`50–60%`) of `90s` on L1, L3 and L6 and `60s` on short, L2, L4, L5 and L7. Inter-set recovery equals `((reps - 1) * rec * 60 - reps * float_s) / (reps - 1)` (`2m` on short/L1/L3, `2.5m` on L2, `3m` on L6, `3.5m` on L4/L5/L7), preserving exact total main-set duration.
- **`progressive`**: same repetitions, block minutes and inter-block recovery as `standard`. Each block is a `ramp` step (`Progressive Threshold`, `group_key: "main"`) rising from `93–97%` to `99–104%` on short and L1–L4, or `93–97%` to `98–102%` on L5–L7.
- **`pyramid`**: symmetric duration pyramid using the level-appropriate Threshold target band with exact same total work and total main-set duration as `standard`:

| Level | Blocks (min) | Recovery between blocks | Main-set total |
|---|---:|---:|---:|
| Short | 3-6-3 | 2 min | 16 min |
| 1 | 4-8-8-4 | 4 min | 36 min |
| 2 | 6-12-6 | 4 min | 32 min |
| 3 | 6-10-10-6 | 4 min | 44 min |
| 4 | 8-14-8 | 5 min | 40 min |
| 5 | 9-18-9 | 5 min | 46 min |
| 6 | 10-20-10 | 3 min | 46 min |
| 7 | 12-21-12 | 5 min | 55 min |

#### VO2 Max archetypes (`vo2_max`)

- **`standard`**: steady blocks from the VO2 Max ladder with duration-keyed targets (`2m: 112–118%`, `3m: 110–116%`, `4m: 108–114%`, `5m: 106–112%`).
- **`micro_intervals`**: 2:1 VO2 micro-intervals consisting of `60s` `VO2 60s on` (`group_key: "main"`) and `30s` `VO2 30s off` (`55–63%`, `group_key: "recovery"`), omitting the trailing `30s` off at the end of each set before the inter-set recovery (`50–60%`). Using 60-second work legs preserves authentic Z1–Z2 recovery without grey-zone float, keeps every step `>= 30s`, and allows `main_set_factor` tapering to scale work legs in 30-second increments:

| Level | Sets x reps (60s/30s) | On target | Off target | Recovery between sets | Main-set total |
|---|---:|---:|---:|---:|---:|
| Short | 2 x 4 | 114–120% | 55–63% | 6 min | 17.0 min |
| 1 | 3 x 3 | 114–120% | 55–63% | 5 min | 22.0 min |
| 2 | 3 x 4 | 114–120% | 55–63% | 5 min | 26.5 min |
| 3 | 3 x 5 | 113–119% | 55–63% | 3 min | 27.0 min |
| 4 | 3 x 6 | 113–119% | 55–63% | 3.5 min | 32.5 min |
| 5 | 4 x 5 | 111–117% | 55–63% | 2.5 min | 35.5 min |
| 6 | 3 x 7 | 108–114% | 55–63% | 2.5 min | 35.0 min |
| 7 | 4 x 6 | 110–116% | 55–63% | 3.5 min | 44.5 min |

- **`hard_start`**: same repetitions, block minutes and inter-block recovery as `standard`. Each interval opens with a fast-start `VO2 hard start` (`30s` on 2-minute intervals; `60s` on 3–5 minute intervals) at `[min(base_low + 4, 116), min(base_high + 4, 120)]` (`<= 120%` FTP) and settles into `VO2 settle` for the remaining seconds at `[base_low - 2, base_high - 2]` (both `group_key: "main"`). Applies to `SHORT_MAIN_SETS` identically.
- **`descending`**: descending-duration VO2 ladder matching `standard`'s exact total main-set duration, using duration-banded VO2 targets (`<=90s: 114–120%`, `91–150s: 112–118%`, `151–210s: 110–116%`, `211–270s: 108–114%`, `>270s: 106–112%`):

| Level | Blocks (min) | Recovery between blocks | Main-set total |
|---|---:|---:|---:|
| Short | 3-2-2-1 | 3 min | 17 min |
| 1 | 3-2.5-2-1.5-1 | 3 min | 22 min |
| 2 | 3-3-2-2-1-1 | 3 min | 27 min |
| 3 | 4-3.5-3-2.5-2 | 3 min | 27 min |
| 4 | 4-4-3-3-2-2 | 3 min | 33 min |
| 5 | 5-4.5-4-3.5-3 | 4 min | 36 min |
| 6 | 5-4.5-4-3-2.5 | 4 min | 35 min |
| 7 | 5-5-4-4-4-3 | 4 min | 45 min |

#### Over-Under archetypes (`over_under`)

- **`standard`**: repeating 2:1 or 3:1 `Under` (`88–94%`) / `Over` (`102–108%`) segments from the Over-Under ladder.
- **`tight`**: same repetitions, block minutes and inter-block recovery as `standard`, using rapid 1-minute alternating `Under` (`85–91%`) and `Over` (`99–105%`) segments (both `group_key: "main"`). Even-minute blocks (`6, 12, 16, 20`) repeat `(mins / 2)` pairs of `60s Under` / `60s Over`; odd-minute blocks (`9, 15`) start with `60s Under` followed by `((mins - 1) / 2)` pairs of `60s Over` / `60s Under`, finishing on `Under`.
- **`ramped`**: same repetitions, block minutes, cycle lengths (`OVER_UNDER_CYCLES`) and inter-block recovery as `standard`. Each cycle consists of two `ramp` steps (`group_key: "main"`): `Under to Over` for `under` minutes ramping `86–90% → 100–104%`, followed by `Over to Under` for `over` minutes ramping `102–106% → 88–92%`.

#### Calibration summary (verified against `Metrics::WorkoutCalculator`)

Across all 7 progression levels and every integer duration from 30 to 120 minutes (8,918 archetype–level–duration combinations), every intensity archetype meets `<= 120%` FTP, `>= 30s` step duration, exact duration sum, and stays strictly inside `±5%` TSS and `±0.03` IF of `standard`:

| Subtype | Archetype | Max `\|ΔTSS\|` vs `standard` | Max `\|ΔIF\|` vs `standard` |
|---|---|---:|---:|
| `tempo` | `surges` | 1.19% | 0.0046 |
| `tempo` | `broken` | 0.41% | 0.0015 |
| `tempo` | `pyramid` | 0.20% | 0.0008 |
| `sweet_spot` | `bursts` | 1.23% | 0.0051 |
| `sweet_spot` | `progressive` | 0.10% | 0.0004 |
| `sweet_spot` | `broken` | 0.58% | 0.0024 |
| `threshold` | `broken` | 0.93% | 0.0040 |
| `threshold` | `progressive` | 0.38% | 0.0017 |
| `threshold` | `pyramid` | 0.44% | 0.0018 |
| `vo2_max` | `micro_intervals` | 4.36% | 0.0192 |
| `vo2_max` | `hard_start` | 1.33% | 0.0060 |
| `vo2_max` | `descending` | 2.16% | 0.0097 |
| `over_under` | `tight` | 2.43% | 0.0104 |
| `over_under` | `ramped` | 1.73% | 0.0075 |

Short-duration fitting (30–45 minutes) uses each archetype's verified `SHORT_MAIN_SETS` form above.

#### Main-set summaries (`main_set_summary`)

Format half-minute values with one decimal (e.g. `2.5`, `7.5`) and whole minutes as integers:

| Archetype | `main_set_summary` format |
|---|---|
| `standard` | `<reps> x <mins> min, <rec> min recovery between blocks` (Over-Unders appends ` (<under> min under / <over> min over)`) |
| `tempo` / `surges` | `<reps> x <mins> min tempo with 30 sec surges every <cycle> min, <rec> min recovery between blocks` |
| `sweet_spot` / `bursts` | `<reps> x <mins> min sweet spot with 30 sec threshold bursts every <cycle> min, <rec> min recovery between blocks` |
| `tempo`, `sweet_spot`, `threshold` / `broken` | `<reps> x (2 x <half> min with <float> easy float), <inter_rec> min recovery between sets` |
| `tempo`, `threshold` / `pyramid` | `<b1>-<b2>-... min pyramid, <rec> min recovery between blocks` |
| `sweet_spot`, `threshold` / `progressive` | `<reps> x <mins> min progressive ramp, <rec> min recovery between blocks` |
| `vo2_max` / `micro_intervals` | `<sets> x (<reps> x 60 sec on / 30 sec off), <set_rec> min recovery between sets` |
| `vo2_max` / `hard_start` | `<reps> x <mins> min (<surge_s> sec hard start + settle), <rec> min recovery between blocks` |
| `vo2_max` / `descending` | `<b1>-<b2>-... min descending intervals, <rec> min recovery between blocks` |
| `over_under` / `tight` | `<reps> x <mins> min (1 min under / 1 min over), <rec> min recovery between blocks` |
| `over_under` / `ramped` | `<reps> x <mins> min ramped over-unders (<under> min up / <over> min down), <rec> min recovery between blocks` |

## 15. Endurance workouts

Endurance does not need a 1–7 interval ladder.

Normal structure:

- progressive warm-up into Z2;
- long steady blocks at 60–72% FTP;
- optional subtle progressive/ramped blocks later in Build/Speciality, staying <=75%;
- simple cool-down.

When a new endurance workout is materialised, manually added, or explicitly selected with Change workout, randomly choose one of five profiles with equal probability:

- `sustained`: one sustained block at 65–72% FTP;
- `alternating`: alternating low (64–68%) and high (70–74%) endurance blocks;
- `undulating`: undulating ramps rising from the low band (64–68%) to the high band (70–74%) and falling back again;
- `progressive`: one continuous ramp rising from 64–68% to 70–74% FTP across the main set (`main_set_summary`: `Progressive endurance from 64–68% to 70–74% FTP`);
- `stepped_pyramid`: five symmetric steady blocks (`Low endurance` 64–68% → `Mid endurance` 67–71% → `Upper endurance` 70–74% → `Mid endurance` 67–71% → `Low endurance` 64–68%) distributing the main-set duration in 30-second increments (`main_set_summary`: `Stepped endurance pyramid through 64–74% FTP`).

Alternating and undulating profiles use an even number of roughly five-minute blocks, distributing the available main-set duration in 30-second increments. `stepped_pyramid` divides `(main_set_seconds / 30)` across its five steps and allocates any remainder (`0..4` 30-second units) symmetrically: `[0, 0, 0, 0, 0]`, `[0, 0, 1, 0, 0]`, `[0, 1, 0, 1, 0]`, `[0, 1, 1, 1, 0]`, `[1, 1, 0, 1, 1]`. Across 30–180 minutes, `progressive` stays within +1.6% TSS and `stepped_pyramid` within ±0.3% TSS of `sustained`. All five profiles retain the usual warm-up, cool-down and exact total duration.

This is an explicit exception to deterministic workout selection. Persist the chosen variation and canonical steps; ordinary requests must not redraw structured or completed workouts. Forecasts use the sustained profile deterministically and actual metrics are recalculated on materialisation. Same shuffle cycles `sustained → alternating → undulating → progressive → stepped_pyramid → sustained`; duration changes retain the chosen profile. Copying retains the original structure.

Do not turn Endurance into Tempo simply to increase TSS.

## 16. Recovery workouts

Default 45–55% FTP.

Keep simple and easy. A gentle ramp inside that band is fine. Avoid “activation” efforts that materially change the recovery purpose.

---

# Part D — Warm-up, cool-down and exact duration

## 17. Structured warm-ups

Warm-ups are workout-type specific.

### Recovery

- 5–8 min gentle ramp 40–50% → 50–55%.

### Endurance

- 8–12 min ramp 45–55% → 65–70%.

### Tempo / Sweet Spot

Preferred when duration allows:

1. 8–10 min ramp 45–55% → 70–75%.
2. 2 x 30 sec at 90–100% with 60 sec at 50–60%.
3. 2–3 min easy 50–60%.

### Threshold

Preferred:

1. 10 min ramp 45–55% → 75%.
2. 2–3 x 30 sec at 95–105% with 60 sec easy.
3. 3 min easy.

### VO2 / Over-under

Preferred:

1. 10–12 min ramp 45–55% → 75%.
2. 3 x 30 sec at 105–115% with 60 sec easy.
3. 3–5 min easy before main set.

For shorter 30–45 minute workouts, compress warm-up while preserving at least a sensible progressive start.

## 18. Cool-downs

Cool-downs are simpler than warm-ups.

Preferred:

- 5–10 minutes ramping from roughly 55–60% down to 40–50%.

Short sessions may use 5 minutes. Longer sessions can use 8–10.

## 19. Exact-duration fitting algorithm

Given requested duration D:

1. Select nominal main-set ladder entry for progression level.
2. Add preferred warm-up and cool-down.
3. If total < D:
   - first add easy Endurance/Z1-Z2 filler in logical locations;
   - then slightly lengthen warm-up/cool-down inside safe bounds;
   - never add extra hard intervals solely to consume spare minutes unless the next defined variation is appropriate for that progression level.
4. If total > D:
   - reduce optional easy filler;
   - compress warm-up/cool-down to their safe minimums;
   - if still too long, select the next lower main-set level/shorter variation.
5. Continue until exact sum = D.
6. The final adjustment can be a small easy block so every normal workout matches duration exactly.

Do not create sub-30-second junk steps simply to solve arithmetic. Prefer adjustments in 30-second or 1-minute units where possible.

---

# Part E — Workout variations and manual changes

## 20. Variation keys

`Shuffle: Same` must not be random.

Each intensity subtype defines 3–4 deterministic structural archetypes (§14.1) with similar load. For example, Threshold level 3 includes:

- `standard`: `4 x 8 min` / 4 min recovery;
- `broken`: `4 x (2 x 4 min / 90 s float)` / 2 min recovery;
- `progressive`: `4 x 8 min` ramp 93–97% → 99–104% / 4 min recovery;
- `pyramid`: `6-10-10-6 min` / 4 min recovery.

Variations should target roughly similar time-in-zone and estimated TSS/IF.

Store/derive a `variation_key` and rotate to the next key on each Same shuffle.

Variation keys describe the profile and are declared per subtype in `Training::Rules`:

- recovery: `steady`, `gentle_ramp`;
- endurance: `sustained`, `alternating`, `undulating`, `progressive`, `stepped_pyramid`;
- intensity subtypes (`tempo`, `sweet_spot`, `threshold`, `vo2_max`, `over_under`): declared per subtype in §14.1;
- openers: `activation`.

### Deterministic archetype cycling in plan generation

During plan generation (`PlanBuilder`), normal intensity prescriptions cycle deterministically through their subtype's declared variation keys (§14.1) using a zero-based per-subtype chronological ordinal across the plan (`keys[ordinal % keys.length]`): the first scheduled Threshold workout uses `standard`, the second `broken`, the third `progressive`, the fourth `pyramid`, the fifth `standard`, and so on. Persist the chosen `variation_key` on the outline so preview forecasts and materialised sessions match deterministically. Tapered intensity sessions (`taper_reduced_intensity`) and return-to-training stage 3 Tempo use `standard` and do not advance the archetype cycle. Endurance continues to use `sustained` for forecasts and the random-once-and-persisted rule in §15 on materialisation.

### Legacy `redistributed_recovery` retirement

`redistributed_recovery` is retired from new generation and shuffles. Immutable completed workouts may retain `"redistributed_recovery"` untouched; a data migration rebuilds any uncompleted future `"redistributed_recovery"` workouts onto `"standard"`. Code keeps a safe fallback for legacy reads (building `"standard"` or the legacy shift if ever invoked, and stepping `next_key("redistributed_recovery", subtype:)` to the subtype's first non-standard archetype rather than raising). Legacy single-letter keys remain only in immutable completed history.

Target tolerance for Same shuffle:

- duration: identical;
- TSS: within ±5% of `standard` (calibrated across levels 1–7);
- IF: within ±0.03 of `standard` (calibrated across levels 1–7);
- subtype: identical.

If no alternate structure can satisfy tolerance, use the closest valid variation and show its metrics before applying.

## 21. Harder / Easier manual shuffle

Affects this workout only.

These actions are directional in total planned load:

- Calculate current load from the canonical steps and candidate load from generated steps, both at the owning rider's current FTP.
- Easier requires strictly lower estimated TSS and a lower displayed whole-number TSS; Harder requires strictly higher values for both. For the displayed comparison, first round to the database column's decimal precision, then to a whole number, matching persistence and the UI. Hidden rounding differences do not count.
- For intensity sessions, search lower levels nearest first for Easier, or higher levels nearest first for Harder, within 1..7 and the applicable saved/reduced-period ceiling. Skip non-monotonic ladder entries and ineffective duration fits. A higher requested level that fits below the current effective level is not a Harder candidate.
- At each candidate level, prefer the saved variation, then other valid variations in their declared rule order. Select the first qualifying replacement. If directional levels are exhausted, evaluate variations at the current level, subject to the ceiling. Endurance/Recovery have no intensity progression level and evaluate only their valid profiles using the same order.
- Keep subtype and exact duration; use the existing fitter, ladders and normal target ranges. Retain saved target-lowering/easy-filler choices, tapered main-set factors and return-stage power limits. Preserve the workout's purpose and automatic generation references.
- If no candidate qualifies, persist no changes and explain the limit: `No lower-load option is available at this duration. Try Shorter or Change workout.` Harder substitutes `higher-load` and `Longer`. Repeated presses never wrap to an unsuitable profile.

For example, 60-minute Over-Unders level 3 is approximately 64.2 TSS. Easier skips level 2 (68.2 TSS) and selects level 1 (59.4 TSS). Recovery profile differences may be too small to change displayed TSS, in which case the action reports the limit.

For a normal 60-minute Endurance workout, alternating is approximately 44.94 TSS (displayed as 45), undulating 44.81 (45), progressive 44.80 (45), sustained 44.16 (44) and stepped pyramid 44.13 (44). Easier from alternating selects sustained; another Easier press reports the limit. Harder from sustained selects alternating in the declared profile order (`sustained → alternating → undulating → progressive → stepped_pyramid`). The selector takes the first qualifying profile, rather than sorting all profiles by TSS. It does not repeatedly lower aerobic power targets; further reductions require Shorter or Change workout.

The implementation branches on subtype membership in `Training::Rules::LADDERS` in `Workouts::DirectionalAdjustment#candidate_levels`. Aerobic candidates use a single internal level-1 generator argument; `ExactDurationFitter#fit_aerobic` ignores the ladder and returns a `nil` progression level. See the [manual adjustment sequence](diagrams/sequence-cyclefar-directional-adjustment.puml) and its [rendered diagram](diagrams/png/sequence-cyclefar-directional-adjustment.png).

Do not update plan progression bias from this action.

## 22. Shorter / Longer

- adjust exactly 15 minutes per action;
- minimum = 30 minutes;
- no maximum;
- regenerate structure to fit new duration;
- explicit Longer may exceed configured daily availability;
- this change applies only to that workout unless rider separately chooses a replan through Change Workout.

## 23. Change Workout

Rider chooses a new type and/or duration.

Generate a fresh valid workout at a progression level appropriate to current phase, then compare old/new load.

Treat as materially different if either:

- easy ↔ intensity intent changes; or
- estimated TSS changes by >=15%; or
- IF changes by >=0.08.

If material, offer optional near-term replan. Do not force it.

---

# Part F — Planned metrics and load control

## 24. Representative target for metrics

Because prescriptions are ranges, planned metrics need a deterministic representative power.

For steady step:

```text
representative_pct = (low_pct + high_pct) / 2
power = ftp * representative_pct / 100
```

For a ramp, linearly interpolate between the midpoint of the starting range and midpoint of the ending range across the step.

Use one-second samples internally for metrics. Workout sizes are small enough for V1; optimise later only if needed.

## 25. Estimated Normalized Power

Implement the conventional planned-power approximation:

1. Produce representative one-second power series.
2. Compute a 30-second rolling average power series.
3. Raise each rolling-average value to the fourth power.
4. Take the mean.
5. Take the fourth root.

For the initial <30 seconds, either:

- use a progressively sized rolling window until 30 samples exist; or
- use the first 30-second average once available.

Choose one approach, document it in code and lock it with tests. Since all V1 workouts are >=30 minutes, the edge has negligible plan-level effect.

The implemented calculator uses a progressively growing window for the first 29 samples, then a rolling 30-second window across step boundaries. Metrics specs lock this choice. `Metrics::NormalizedPower` holds this accumulator, and ridden metrics from uploaded FIT files (FBK-004) use it too, so planned and ridden NP are comparable.

Call the result `estimated_np_watts` in code/UI where displayed.

## 26. IF, TSS and work

```text
IF  = estimated_np_watts / ftp
TSS = duration_hours * IF^2 * 100
work_kj = sum(power_watts_each_second) / 1000
```

Round for UI:

- IF: 2 decimals;
- TSS: nearest whole number or 1 decimal in detail view;
- work: nearest whole kJ.

Internally keep sufficient precision.

### Ridden figures

Ridden figures for a cycling activity use the same formulas and `Metrics::NormalizedPower` over the recorded one-second samples, with a different FTP:

- a ride linked to a completed workout uses that workout's frozen `completed_ftp_watts`;
- an unlinked ride (ADR 0002) uses the FTP in force on its local date: the newest FTP reading on or before it, highest ID on a tie, or the earliest reading for a ride before the first.

Garmin's own TSS and IF are never used. Ridden figures and imported activities have **no engine effect** in Stage 1: weekly totals, the §27 cap, feedback evaluation (§29–§32), adaptation proposals, missed handling and statuses ignore them. Actual load feeding planning is Garmin Stage 2 and needs its own ADR.

### Outline workouts >14 days

Weekly totals need future load estimates even before detailed steps are persisted.

For each outline prescription:

- generate an ephemeral representative workout definition in memory using the planned phase/progression level;
- calculate forecast metrics;
- persist/store estimated TSS/IF/work on the outline record if useful;
- do **not** persist its steps until it enters the 14-day horizon.

When materialised, recalculate metrics from the actual chosen variation. Small changes from forecast are acceptable and should roll into weekly totals.

## 27. Weekly TSS growth cap

V1 default hard-week progression cap:

- no automatically generated hard week should exceed the most recent comparable hard week's planned TSS by more than **8%**.

This is a product heuristic, not a claim that 8% is a universal physiological threshold.

### Comparable week

Do not compare against:

- partial first week;
- recovery week;
- taper week;
- time-off week;
- illness/re-entry week.

After a recovery week, compare the next hard week against the hard week immediately before recovery.

### Enforcement order

When a generated week exceeds cap:

1. lower progression level of broad/specific interval workouts, highest-load session first;
2. select lower-load valid variations;
3. lower work-target location within the allowed target range;
4. for broad Intervals only, choose a less demanding valid subtype if compatible with goal/phase;
5. add easy filler rather than hard work where duration must be preserved;
6. if still impossible because the rider has explicitly expanded availability, use the lowest valid generated load and show a non-blocking warning that the requested schedule itself creates a larger load jump.

Do not silently shorten normal hard-week availability merely to satisfy the cap. Recovery/taper/re-entry are separate exceptions.

Manual one-off Harder/Longer edits may make the week exceed this cap. Show the resulting weekly load but do not block the rider.

---

# Part G — Feedback and adaptation

## 28. Expected RPE bands

Use these only as adaptation heuristics:

| Subtype | Expected RPE |
|---|---:|
| Recovery | 1–3 |
| Endurance | 2–4 |
| Tempo | 4–6 |
| Sweet Spot | 5–7 |
| Threshold | 7–9 |
| VO2 Max | 8–10 |
| Over-under | 7–9 |

## 29. Single-workout feedback evaluation

Feedback fields:

- RPE 1–10;
- completion quality.

### Completed as planned

- RPE inside expected band: no immediate adaptation; follow planned progression.
- RPE at least 2 points below expected lower bound on an intensity workout: propose making the next comparable detailed workout one progression level harder, subject to TSS cap.
- RPE above expected upper bound: propose one-level reduction to next comparable detailed workout.

For Recovery/Endurance, unusually low RPE is not a reason to turn the next session into intensity. Normally do nothing. Unusually high RPE may justify lowering the next comparable easy session's target/structure.

### Struggled but completed

Propose reducing the next comparable intensity workout by one progression level. If another hard workout occurs within 48 hours and is broad `Intervals`, the proposal may also choose a less demanding subtype or lower level while keeping the day an intensity day.

### Could not complete

Propose:

- next comparable intensity workout: reduce by two levels (minimum 1);
- if there is another intensity workout within 48 hours: reduce it one level as well;
- never add volume elsewhere to “make up” failed work.

All of the above are proposals, not automatic changes.

## 30. What “comparable” means

Priority:

1. same subtype;
2. same broad intensity family (Tempo/Sweet Spot/Threshold or VO2/Over-under as appropriate);
3. next broad `Intervals` session if subtype was engine-selected.

Do not modify Endurance because a Threshold workout was hard unless the proposed adaptation is explicitly reducing overall near-term load after a severe failure pattern.

## 31. Near-term adaptation scope

Single-workout feedback may alter only workouts in the next 14 days.

Never alter:

- completed workouts;
- rider's availability template;
- target event;
- plan goal/discipline;
- phase dates merely because of one hard session.

## 32. Repeated feedback and long-term bias

Track recent accepted feedback state per intensity family/subtype in `TrainingPlan#progression_state`.

A clear pattern is:

- at least 2 of the last 3 comparable completed intensity workouts were “too hard” (struggled/could-not-complete or above expected RPE); or
- at least 2 of the last 3 were clearly “too easy” (completed as planned and >=2 RPE points below expected lower bound).

When a pattern exists, include a long-term progression-bias change in the adaptation proposal:

- too hard: bias -1;
- too easy: bias +1;
- clamp total bias -2..+2.

This bias affects future workout generation when outline workouts later enter the 14-day window. It does not require rewriting the whole distant calendar.

## 33. Late completion rule

If an older workout is completed late:

- save its feedback normally;
- only offer a new adaptation if the next upcoming workout has not already been completed;
- do not retroactively regenerate anything already completed since the old workout date.

---

# Part H — Missed workouts, schedule changes and time off

## 34. Missed workout: leave unchanged

- retain the workout on its original date with `status = missed`, as required by MIS-001;
- do not add compensatory work;
- preserve future prescriptions.

## 35. Missed workout: move

- rider chooses an empty date;
- preserve structure if moving within a short near-term window and phase context is still sensible;
- if moved across a phase boundary or by >7 days, regenerate at the destination's phase/progression context while keeping requested subtype/duration unless rider previews otherwise;
- recheck weekly TSS and warnings;
- one workout per day.

## 36. Missed workout: replan

Near-term only, normally 7–14 days.

Goals:

- do not “repay training debt” by stacking extra intensity;
- preserve rider-selected intensity/endurance days;
- restore sensible separation/progression;
- drop the missed stimulus if no suitable slot exists;
- respect TSS growth cap.

## 37. Availability change — one week

Create a bounded availability template for that Monday–Sunday week.

Regenerate future/uncompleted prescriptions in the affected week and any immediately dependent near-term progression if needed.

Completed workouts are untouched.

## 38. Availability change — from date onward

Close the previous template and create a new effective template.

Recreate future prescriptions from effective date through plan end at high level, preserving:

- plan phases;
- target event/taper;
- time off;
- completed workouts;
- accepted progression bias.

Materialise the next 14 days again where needed.

## 39. Time off

No normal workouts during time-off dates.

Do not automatically extend plan end date in V1. Event date is always fixed; non-event plans also keep their original end date for predictable behaviour.

### Holiday / Event / Other

After the break:

- resume from approximately the progression level reached immediately before the break rather than jumping to the calendar's originally projected higher level;
- continue progressing from there;
- accept that a plan may finish at a slightly lower progression level after a long break.

### Illness / Recovery

After time off, rider chooses `return_ramp_days`.

Build a re-entry curve over that period.

Suggested deterministic stages based on percentage of ramp elapsed:

- first 25%: Recovery/low Endurance only, 45–60%; 50–70% of normal scheduled duration;
- 25–50%: Endurance, 55–68%; 60–80% normal duration;
- 50–75%: Endurance + optional low Tempo on an intensity day; 70–90% duration;
- final 25%: reintroduce the scheduled subtype at progression level 1–2 below pre-break level, up to normal duration;
- after ramp: resume normal schedule, progressing from the reduced level rather than instantly jumping to the old calendar projection.

If the rider selects a very short ramp (e.g. 2–3 days), collapse stages proportionally; do not schedule multiple workouts on the same day.

The user explicitly chooses ramp length, but the engine chooses the stepped content.

Return stages use 60/70/80/100% duration factors with the existing 30-minute minimum. The first two stages constrain main-set targets to 45–60% and 55–68% FTP; warm-up, recovery and cool-down steps may remain easier but cannot exceed the stage ceiling. The third stage uses level-1 Tempo on intensity days, with primers also capped at the normal Tempo band's 87% upper limit, or normal Endurance on easy days. Saved power limits apply to every initial endurance profile and survive later horizon materialisation. Explicit profile regeneration remains deterministic.

Pre-break progression uses the latest planned or completed regular session in the comparable Tempo/Sweet Spot/Threshold or VO2/Over-under family; missed workouts and special items are excluded. Planned sessions allow a future break to use its projected recent training. With no comparable session, use level 1. The final return stage stays one level below this baseline, bounded below by level 1; weekly progression resumes from that reduced level after the selected ramp ends. Holiday/Event/Other resume from the comparable baseline without this reduction. Existing phase, duration-fitting, accepted-bias and load ceilings can reduce the effective level further. Completed history and fixed plan/event end dates are preserved.

---

# Part I — FTP assessments (retired)

## 40–42. No scheduled FTP tests

The engine places no assessments and creates no FTP-test workout records. Configured training dates retain their normal prescriptions in preview, creation and replanning. There is no assessment protocol or completion action. Riders may assess independently and update FTP in Settings.

Sections 41 and 42 are unused; the numbering is kept for cross-references.

---

# Part J — Taper and opener

## 43. Taper goals

Taper should reduce accumulated fatigue while preserving familiarity with intensity.

V1 generated-load target:

- roughly 40–60% lower TSS than a comparable peak hard week by event week, depending on taper length;
- reduce volume more than intensity;
- retain brief intensity touches but sharply reduce hard time-in-zone.

Taper may override normal template.

## 44. Taper implementation

For a 7-day taper:

- early week: one reduced intensity session, roughly 50–70% of its normal hard time-in-zone;
- remaining rides mostly easy Endurance/Recovery and potentially shorter than normal availability;
- day before event: opener;
- no hard workout designed to create residual fatigue in final 48 hours.

For 10–14 day taper:

- first taper week: ~70–80% of normal peak load;
- event week: ~40–60% of normal peak load before the event;
- retain brief intensity exposures.

The final seven dates through the event form the event stage, including for non-Sunday events. The earlier stage of a long taper is prorated by its number of days. Stage targets are 75% and 50% of the highest comparable generated hard-week TSS; partial, recovery and taper weeks are excluded from that reference. Keep configured intensity exposures in the first stage with reduced hard time, then retain one early intensity session in the final stage. Normal intensity power bands remain unchanged. Tapered main sets use 75%/60% of ladder work time, rounded to positive 30-second segments, and saved progression ceilings prevent positive bias from escalating them. Adjust scheduled ride duration toward the stage budget; retain the 30-minute minimum and fixed opener even if sparse availability makes the approximate target infeasible. Do not add training dates to fill a budget.

## 45. Opener workout

Place one day before the event unless there is a specific calendar conflict created by time off; the event goal takes priority over the normal weekly template.

Default duration:

- 30–45 minutes;
- use 30 min for shorter plans/low availability;
- 40–45 min if normal schedule supports it.

Example structure to be fitted exactly:

1. 10 min ramp 45–55% → 70%.
2. 3 x 1 min at 100–108%, 2 min at 50–60%.
3. 3 x 30 sec at 108–118%, 90 sec easy.
4. Remaining time easy 50–65%.
5. 5 min cool-down.

Purpose: activation, not training stress. Name: `Event Opener` (descriptive special case).

---

# Part K — Calendar materialisation

## 46. 14-day window

Detailed horizon is:

```ruby
Date.current..(Date.current + 13.days)
```

A planned executable workout in that range must be structured. Completed and missed records are not materialised. Explicit Add and Copy actions can create structured workouts outside this automatic horizon; moving an already structured workout can also retain its steps outside it. Explicitly opening or completing a due/overdue executable outline materialises that one workout using its saved prescription context, current FTP and accepted bias, with the same reduced-load ceilings and weekly cap. Other outlines remain untouched.

High-level outline outside range stores:

- date;
- phase;
- intent/subtype (where already selected);
- duration;
- purpose;
- forecast load metrics.

## 47. Materialisation inputs

When an outline enters the horizon, use the latest:

- current FTP for watts/metric display;
- accepted progression bias;
- preceding feedback state;
- schedule/time-off state;
- engine version attached to plan.

Do not reinterpret goal/discipline/phase structure.

## 48. Stability rule

Once a detailed workout is generated, keep its structure stable unless one of these explicit events occurs:

- Shuffle;
- Change workout;
- accepted feedback adaptation;
- missed-workout replan;
- schedule change affecting it;
- time-off replan affecting it;
- taper plan operation that explicitly rewrites it.

A mere horizon roll or FTP change is not a reason to change percentage structure.

---

# Part L — Descriptive names and explanations

## 49. Workout names

Use structure-first descriptive names. Non-standard intensity archetypes include their concise archetype label and structure summary; endurance profiles retain `Endurance <N> min` and describe the profile in `main_set_summary`. Format half-minute block durations with one decimal (e.g. `7.5`, `12.5`) and whole-minute durations as integers.

| Subtype / archetype | Pattern | Example |
|---|---|---|
| Standard intensity | `<Subtype> <reps>x<mins>` | `Threshold 3x12`, `VO2 Max 5x4`, `Sweet Spot 2x20`, `Tempo 3x15`, `Over-Unders 3x12` |
| Tempo `surges` | `Tempo Surges <reps>x<mins>` | `Tempo Surges 3x12` |
| Tempo / Sweet Spot / Threshold `broken` | `<Subtype> Broken <reps>x(2x<half>)` | `Threshold Broken 3x(2x6)`, `Sweet Spot Broken 3x(2x7.5)` |
| Tempo / Threshold `pyramid` | `<Subtype> Pyramid <b1>-<b2>-...` | `Tempo Pyramid 9-18-9`, `Threshold Pyramid 6-10-10-6` |
| Sweet Spot `bursts` | `Sweet Spot Bursts <reps>x<mins>` | `Sweet Spot Bursts 3x12` |
| Sweet Spot / Threshold `progressive` | `<Subtype> Progressive <reps>x<mins>` | `Threshold Progressive 3x12`, `Sweet Spot Progressive 2x20` |
| VO2 Max `micro_intervals` | `VO2 Max 60/30s (<sets>x<reps>)` | `VO2 Max 60/30s (3x5)` |
| VO2 Max `hard_start` | `VO2 Max Hard-Start <reps>x<mins>` | `VO2 Max Hard-Start 5x3` |
| VO2 Max `descending` | `VO2 Max Descending <b1>-<b2>-...` | `VO2 Max Descending 4-3.5-3-2.5-2` |
| Over-Unders `tight` | `Over-Unders 1:1 <reps>x<mins>` | `Over-Unders 1:1 3x12` |
| Over-Unders `ramped` | `Over-Unders Ramped <reps>x<mins>` | `Over-Unders Ramped 3x12` |
| Tapered intensity (`main_set_factor`) | `<Subtype> tapered intervals` | `Threshold tapered intervals` |
| Endurance (all 5 profiles) | `Endurance <duration> min` | `Endurance 90 min` |
| Recovery (both profiles) | `Recovery <duration> min` | `Recovery 45 min` |
| Opener | `Event Opener` | `Event Opener` |

Do not generate arbitrary branded names.

## 50. “Why this workout?”

Generate from rule metadata, not AI.

Examples:

- `Build phase threshold session. Progresses sustained time near FTP from your previous threshold level.`
- `Speciality VO2 session for MTB. Develops repeated aerobic-power efforts while keeping your Saturday intensity day.`
- `Recovery-week session. Load is reduced to absorb the previous hard block.`

Store rule/reason codes if helpful; render human text from them.

---

# Part M — Test matrix for the engine

## 51. Required unit/property tests

At minimum, test:

### Zone/target maths

- every subtype stays inside allowed FTP bands;
- target low <= target high;
- no V1 generated work >120% FTP.

### Duration

For each subtype, every declared archetype/variation key, levels 1–7 and representative durations 30/45/60/75/90/120 minutes:

- sum(step durations) == requested duration;
- no zero/negative or sub-30-second steps;
- minimum warm-up/cool-down rules hold where applicable;
- intensity archetypes stay within `±5%` TSS and `±0.03` IF of `standard` at the same duration and level;
- all five endurance profiles stay within endurance bounds (`60–75%` FTP) and comparable TSS;
- `load_adjustments` (`lower_targets`, `main_set_factor`, `return_target_band`, `easy_filler`) and Intervals.icu serialization succeed cleanly;
- legacy `"redistributed_recovery"` falls back safely without raising on `next_key` or generation.

### Plan phases

- 4-week minimum plans;
- 1/3/6 month presets;
- Base included/skipped;
- event taper 7/14 day scenarios;
- phase dates do not overlap and stay inside plan.

### Recovery cycle

- N hard weeks then recovery;
- alignment near phase transition;
- recovery TSS reduction;
- no recovery week inside taper.

### Interval selection

- broad Intervals deterministic cycle by goal/phase for all four non-event goals, independent of all four stored disciplines; Event discipline affects only event Build/Speciality cycles;
- specific subtype never unexpectedly replaced in normal weeks;
- intensity archetypes cycle deterministically by per-subtype chronological ordinal across generated plans, matching forecast and materialised `variation_key`.

### Load cap

- generated hard-week growth <=8% vs comparable reference when feasible;
- recovery weeks excluded from reference;
- next hard week after recovery compares to pre-recovery hard week;
- manual Harder/Longer can exceed cap without mutating future progression.

### Manual Easier/Harder

- repeated actions across every regular subtype and representative durations either move calculated and displayed TSS strictly in the requested direction or reach a finite limit;
- non-monotonic interval ladders and levels that fit down at short durations do not reverse the requested load change;
- Endurance/Recovery evaluate profiles without acquiring an intensity progression level;
- saved taper factors, target/filler adjustments, return bands and applicable progression ceilings survive every candidate;
- preview and application select the same definition for unchanged inputs; a limit leaves all persistence unchanged;
- current canonical metrics, database decimal precision and whole-number display rounding govern the comparison;
- one-off edits preserve automatic generation references, plan bias, unrelated workouts and completed history.

### Feedback

- normal RPE produces no proposal;
- too easy/hard thresholds;
- struggled/could-not-complete reductions;
- proposal not applied until accepted;
- repeated 2-of-3 pattern changes long-term bias only on acceptance;
- late feedback rule.

### FTP change

- planned watts update;
- percentage structure unchanged;
- completed snapshot unchanged.

### Horizon

- automatic materialisation persists steps only in the next 14 days; explicit Add/Copy and retained moved structures are exceptions;
- day entering horizon materialises;
- existing structured workout remains stable.

### Time off

- no workouts in range;
- holiday resumes from pre-break progression level;
- illness/recovery uses selected ramp duration;
- no completed workouts are changed.

### Taper/opener

- event fixed;
- opener day before event;
- opener <=45 min and low load;
- taper overrides normal template without changing event.

### Metrics

Use hand-checkable constant-power fixtures:

- 60 min at 100% FTP -> IF ~1.00, TSS ~100;
- 60 min at 50% FTP -> IF ~0.50, TSS ~25;
- work kJ matches watts x seconds / 1000;
- range midpoint and ramp interpolation rules are deterministic.

These tests matter more than controller/view coverage for the core product.
