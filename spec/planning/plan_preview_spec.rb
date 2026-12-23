require "engine_helper"

RSpec.describe Planning::PlanBuilder do
  def availability(days = { 1 => [ 60, "intervals" ], 3 => [ 90, "endurance" ], 6 => [ 60, "intervals" ] })
    days.to_h do |weekday, (duration, intent)|
      [ weekday.to_s, { enabled: "1", weekday: weekday.to_s, duration_minutes: duration.to_s, intent: intent } ]
    end
  end

  def configuration(**attributes)
    defaults = {
      goal: "increase_ftp", discipline: "road", starts_on: Date.new(2026, 9, 7), duration_mode: "preset",
      duration_months: 3, ftp_watts: 260, include_base: true, progression_mode: "continuous", availability: availability
    }
    Planning::PlanConfiguration.new(**defaults.merge(attributes))
  end

  def preview(**attributes)
    config = configuration(**attributes)
    expect(config).to be_valid
    described_class.new(config).preview
  end

  it "PLN-010 validates all supported goals, disciplines and a repeating availability template" do
    Training::Rules::GOALS.product(Training::Rules::DISCIPLINES).each do |goal, discipline|
      attributes = goal == "event" ? { event_name: "Test Event", event_on: Date.new(2026, 10, 12), event_discipline: discipline } : {}
      expect(configuration(goal: goal, discipline: discipline, **attributes)).to be_valid
    end
    invalid = configuration(availability: {})
    expect(invalid).not_to be_valid
    expect(invalid.errors[:availability]).to include("must include at least one training day")
  end

  it "PLN-010 uses calendar-month presets and custom whole-week durations" do
    start = Date.new(2026, 1, 31)
    expect(preview(starts_on: start, duration_months: 1).ends_on).to eq(Date.new(2026, 2, 27))
    expect(preview(starts_on: start, duration_months: 3).ends_on).to eq(Date.new(2026, 4, 29))
    expect(preview(starts_on: start, duration_months: 6).ends_on).to eq(Date.new(2026, 7, 30))
    expect(preview(starts_on: start, duration_mode: "custom", custom_duration_weeks: 4).ends_on).to eq(Date.new(2026, 2, 27))
    expect(configuration(duration_mode: "custom", custom_duration_weeks: 3)).not_to be_valid
  end

  it "PLN-020 allocates contiguous Base, Build and Speciality phases, or skips Base" do
    with_base = preview
    without_base = preview(include_base: false)
    expect(with_base.phases.map(&:kind)).to eq(%w[base build speciality])
    expect(without_base.phases.map(&:kind)).to eq(%w[build speciality])
    [ with_base, without_base ].each do |plan|
      expect(plan.phases.first.starts_on).to eq(plan.starts_on)
      expect(plan.phases.last.ends_on).to eq(plan.ends_on)
      expect(plan.phases.each_cons(2).all? { |first, second| first.ends_on + 1 == second.starts_on }).to be(true)
    end
  end

  it "PLN-012 overlays N hard weeks then one recovery week without a cycle in continuous mode" do
    cycled = preview(progression_mode: "hard_recovery_cycle", hard_weeks_before_recovery: 3, duration_months: 3)
    continuous = preview(progression_mode: "continuous", duration_months: 3)
    expect(cycled.weeks.map(&:recovery_week)).to eq([ false, false, false, true, false, false, false, false, true, false, false, false, true ])
    expect(continuous.weeks.map(&:recovery_week)).to all(be(false))
    recovery = cycled.weeks.select(&:recovery_week)
    hard = cycled.weeks.reject(&:recovery_week)
    expect(recovery.map(&:estimated_tss).max).to be < hard.map(&:estimated_tss).max
    expect(recovery.flat_map(&:prescriptions).select(&:executable?).map(&:subtype).uniq).to all(be_in(%w[endurance recovery]))
  end

  it "CYF-89 / PLN-020 keeps event taper with or without Base in Continuous mode" do
    [ true, false ].each do |include_base|
      plan = preview(
        goal: "event",
        event_name: "Autumn Classic",
        event_on: Date.new(2026, 12, 6),
        event_discipline: "road",
        progression_mode: "continuous",
        hard_weeks_before_recovery: "invalid",
        include_base: include_base)
      expected = include_base ? %w[base build speciality taper] : %w[build speciality taper]
      expect(plan.phases.map(&:kind)).to eq(expected)
      expect(plan.weeks).to all(have_attributes(recovery_week: false))
      expect(plan.prescriptions.map(&:phase)).to include("taper")
    end
  end

  it "selects broad interval cycles deterministically and preserves specific intents" do
    broad = preview(
      goal: "improve_climbing",
      include_base: false,
      availability: availability(1 => [ 60, "intervals" ], 3 => [ 60, "intervals" ]))
    build = broad.prescriptions.select { |item| item.phase == "build" && item.intent == "intervals" }.map(&:subtype)
    expect(build.first(4)).to eq(%w[threshold vo2_max over_under threshold])
    specific = preview(availability: availability(2 => [ 60, "threshold" ], 5 => [ 90, "endurance" ]))
    expect(specific.prescriptions.select { |item| item.intent == "threshold" }.map(&:subtype).uniq).to eq([ "threshold" ])
  end

  %w[general_fitness increase_ftp improve_endurance improve_climbing].each do |goal|
    it "CYF-86 / PLN-021 keeps #{goal} training independent of submitted discipline in every phase" do
      schedule = availability(
        1 => [ 90, "intervals" ],
        2 => [ 90, "vo2_max" ],
        3 => [ 90, "threshold" ],
        4 => [ 90, "sweet_spot" ],
        5 => [ 90, "tempo" ],
        6 => [ 90, "endurance" ],
        7 => [ 45, "recovery" ])
      baseline = preview(goal: goal, discipline: "road", availability: schedule)
      signature = lambda do |plan|
        plan.prescriptions.map do |item|
          item.to_h.merge(definition: item.definition.to_h.except(:discipline))
        end
      end

      expect(baseline.phases.map(&:kind)).to eq(%w[base build speciality])
      %w[base build speciality].each do |phase|
        items = baseline.prescriptions.select { |item| item.phase == phase }
        expect(items.select { |item| item.intent == "intervals" }).not_to be_empty
        %w[vo2_max threshold sweet_spot tempo endurance recovery].each do |intent|
          expect(items.select { |item| item.intent == intent }).not_to be_empty
          expect(items.select { |item| item.intent == intent }.map(&:subtype).uniq).to eq([ intent ])
        end
      end

      %w[gravel mtb ultra_endurance].each do |discipline|
        alternative = preview(goal: goal, discipline: discipline, availability: schedule)
        expect(alternative.configuration.training_discipline).to eq("road")
        expect(alternative.phases).to eq(baseline.phases)
        expect(signature.call(alternative)).to eq(signature.call(baseline))
        expect(alternative.weeks.map { |week| week.to_h.except(:prescriptions) })
          .to eq(baseline.weeks.map { |week| week.to_h.except(:prescriptions) })
        expect(alternative.warnings).to eq(baseline.warnings)
      end
    end
  end

  it "PLN-022 adds a 7 or 14 day taper, keeps the target event fixed and places a low-load opener" do
    event_attributes = { goal: "event", event_name: "Autumn Classic", event_on: Date.new(2026, 12, 6), event_discipline: "road" }
    short_taper = preview(**event_attributes)
    long_taper = preview(**event_attributes.merge(event_expected_duration_minutes: 360))
    expect(short_taper.phases.last.kind).to eq("taper")
    expect(short_taper.phases.last.ends_on).to eq(Date.new(2026, 12, 6))
    expect(short_taper.phases.last.starts_on).to eq(Date.new(2026, 11, 30))
    expect(long_taper.phases.last.starts_on).to eq(Date.new(2026, 11, 23))
    opener = long_taper.prescriptions.find { |item| item.kind == "opener" }
    expect(opener.scheduled_on).to eq(Date.new(2026, 12, 5))
    expect(opener.duration_minutes).to be_between(30, 45)
    expect(opener.metrics.estimated_tss).to be < 40
    expect(long_taper.prescriptions.find { |item| item.kind == "event" }.scheduled_on).to eq(Date.new(2026, 12, 6))
  end

  it "CYF-85 uses event discipline for Build/Speciality, preserving Base and explicit session types" do
    attributes = { goal: "event", discipline: "road", event_name: "Trail race", event_on: Date.new(2026, 12, 6),
      availability: availability(1 => [ 90, "intervals" ], 3 => [ 90, "threshold" ]) }
    road = preview(**attributes, event_discipline: "road")
    mtb = preview(**attributes, event_discipline: "mtb")
    signature = ->(items) { items.map { |item| [ item.scheduled_on, item.subtype, item.duration_minutes, item.definition&.steps, item.metrics ] } }
    expect(signature.call(mtb.prescriptions.select { |item| item.phase == "base" })).to eq(signature.call(road.prescriptions.select { |item| item.phase == "base" }))
    %w[build speciality].each do |phase|
      expect(mtb.prescriptions.select { |item| item.phase == phase && item.intent == "intervals" }.map(&:subtype))
        .not_to eq(road.prescriptions.select { |item| item.phase == phase && item.intent == "intervals" }.map(&:subtype))
    end
    expect(mtb.prescriptions.select { |item| item.intent == "threshold" && item.phase != "taper" }.map(&:subtype).uniq).to eq([ "threshold" ])
    descriptive = preview(**attributes, event_discipline: "mtb", event_name: "Renamed race", event_distance_km: 150, event_elevation_m: 3000)
    expect(signature.call(descriptive.prescriptions)).to eq(signature.call(mtb.prescriptions))
    expect(Planning::PreviewPresenter.new(mtb).discipline_label).to eq("MTB")
  end

  it "CYF-77 keeps configured workout dates and loads in short and long plans without FTP-test replacements" do
    [ 4, 5, 12, 26 ].each do |weeks|
      result = preview(duration_mode: "custom", custom_duration_weeks: weeks)
      dates = (result.starts_on..result.ends_on).select { |date| [ 1, 3, 6 ].include?(date.cwday) }
      expect(result.prescriptions.map(&:scheduled_on)).to eq(dates)
      expect(result.prescriptions.map(&:kind).uniq).to eq([ "workout" ])
      expect(result.prescriptions).to all(have_attributes(metrics: be_present, duration_minutes: be >= 30))
    end
  end

  it "PLN-021 cycles intensity archetypes deterministically by per-subtype chronological ordinal" do
    schedule = availability(
      1 => [ 90, "tempo" ],
      2 => [ 90, "sweet_spot" ],
      3 => [ 90, "threshold" ],
      4 => [ 90, "vo2_max" ],
      6 => [ 90, "endurance" ])
    plan = preview(
      duration_mode: "custom",
      custom_duration_weeks: 6,
      progression_mode: "hard_recovery_cycle",
      hard_weeks_before_recovery: 3,
      availability: schedule)

    expected_cycles = {
      "tempo" => %w[standard surges broken pyramid standard],
      "sweet_spot" => %w[standard bursts progressive broken standard],
      "threshold" => %w[standard broken progressive pyramid standard],
      "vo2_max" => %w[standard micro_intervals hard_start descending standard]
    }
    expected_cycles.each do |subtype, expected_keys|
      items = plan.prescriptions.select { |item| item.subtype == subtype }
      expect(items.map { |item| item.definition.variation_key }).to eq(expected_keys)
    end

    endurance_keys = plan.prescriptions.select { |item| item.subtype == "endurance" }.map { |item| item.definition.variation_key }
    expect(endurance_keys).to all(eq("sustained"))
    repeated = preview(
      duration_mode: "custom",
      custom_duration_weeks: 6,
      progression_mode: "hard_recovery_cycle",
      hard_weeks_before_recovery: 3,
      availability: schedule)
    expect(repeated.prescriptions).to eq(plan.prescriptions)
  end

  it "PLN-021 cycles archetypes per selected subtype for broad intervals slots" do
    plan = preview(
      goal: "improve_climbing",
      include_base: false,
      duration_mode: "custom",
      custom_duration_weeks: 8,
      availability: availability(1 => [ 90, "intervals" ], 4 => [ 90, "intervals" ]))

    %w[threshold vo2_max over_under].each do |subtype|
      items = plan.prescriptions.select { |item| item.subtype == subtype }
      keys = Workouts::Variations.keys_for(subtype)
      expected = items.each_index.map { |ordinal| keys[ordinal % keys.length] }
      expect(items.length).to be >= keys.length
      expect(items.map { |item| item.definition.variation_key }).to eq(expected)
    end
  end

  it "PLN-013 caps generated comparable hard-week load growth at 8% when the schedule permits" do
    plan = preview(duration_months: 6)
    comparable = plan.weeks.reject do |week|
      week.partial || week.recovery_week || week.phase == "taper" || week.warning
    end
    expect(comparable.each_cons(2).all? { |first, second| second.estimated_tss <= first.estimated_tss * 1.08 + 1e-8 }).to be(true)
  end

  it "returns immutable in-memory preview data" do
    plan = preview
    expect { plan.phases << plan.phases.first }.to raise_error(FrozenError)
    expect { plan.weeks.first.prescriptions << plan.weeks.first.prescriptions.first }.to raise_error(FrozenError)
  end
end
