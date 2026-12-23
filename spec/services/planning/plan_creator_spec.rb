require "rails_helper"

RSpec.describe Planning::PlanCreator, type: :service do
  let(:user) { create(:user) }
  let(:start) { Date.new(2026, 9, 7) }
  let(:horizon_end) { start + 13 }

  # The detail horizon is relative to today (GEN-001), so freeze today at the
  # plan start; otherwise the expectations depend on the wall-clock date.
  before { travel_to start }

  def configuration
    Planning::PlanConfiguration.new(goal: "increase_ftp", discipline: "road", starts_on: start, duration_mode: "preset", duration_months: 3, ftp_watts: 260, include_base: true, progression_mode: "hard_recovery_cycle", hard_weeks_before_recovery: 3, availability: { "1" => { enabled: "1", weekday: "1", duration_minutes: "60", intent: "intervals" }, "3" => { enabled: "1", weekday: "3", duration_minutes: "90", intent: "endurance" }, "6" => { enabled: "1", weekday: "6", duration_minutes: "60", intent: "intervals" } })
  end

  it "PLN-013 persists the same preview transactionally with only the 14-day horizon structured" do
    preview = Planning::PlanBuilder.new(configuration).preview
    plan = described_class.new(configuration, user: user).create!
    expect(plan).to be_active
    expect(plan.reload.engine_version).to eq("v1.1")
    expect(plan.planned_workouts.pluck(:kind).uniq).to eq([ "workout" ])
    expect(plan.plan_phases.map { |phase| [ phase.kind, phase.starts_on, phase.ends_on ] }).to eq(preview.phases.map { |phase| [ phase.kind, phase.starts_on, phase.ends_on ] })
    expect(plan.planned_workouts.count).to eq(preview.prescriptions.count { |item| item.kind != "event" })
    expect(plan.planned_workouts.where(scheduled_on: start..horizon_end)).to be_present.and all(be_structured)
    expect(plan.planned_workouts.structured.pluck(:scheduled_on)).to all(be_between(start, horizon_end))
    expect(plan.planned_workouts.structured).to all(satisfy { |workout| workout.workout_steps.sum(:duration_seconds) == workout.duration_minutes * 60 })
    expect(plan.planned_workouts.outline.where(kind: :workout).where("scheduled_on > ?", horizon_end)).to exist
    expect(plan.availability_templates.sole.availability_slots.count).to eq(3)
  end

  it "materialises a later outline idempotently when it enters the horizon" do
    plan = described_class.new(configuration, user: user).create!
    future = plan.planned_workouts.outline.where(kind: :workout).order(:scheduled_on).first
    Planning::WorkoutBuilder.new(plan, date: future.scheduled_on).call
    expect(future.reload).to be_structured
    expect(future.workout_steps).not_to be_empty
  end

  it "PLN-013 / PLN-021 persists cycled intensity variation_keys so preview forecasts match materialised workouts" do
    config = Planning::PlanConfiguration.new(
      goal: "increase_ftp",
      discipline: "road",
      starts_on: start,
      duration_mode: "custom",
      custom_duration_weeks: 8,
      ftp_watts: 260,
      include_base: false,
      progression_mode: "continuous",
      availability: {
        "1" => { enabled: "1", weekday: "1", duration_minutes: "90", intent: "threshold" },
        "3" => { enabled: "1", weekday: "3", duration_minutes: "90", intent: "endurance" },
        "5" => { enabled: "1", weekday: "5", duration_minutes: "90", intent: "vo2_max" }
      })
    preview = Planning::PlanBuilder.new(config).preview
    allow(Workouts::Variations).to receive(:for_generation).and_call_original
    allow(Workouts::Variations).to receive(:for_generation).with("endurance", current_key: "sustained").and_return("stepped_pyramid")

    plan = described_class.new(config, user: user).create!

    preview_by_date = preview.prescriptions.index_by(&:scheduled_on)
    intensity_workouts = plan.planned_workouts.where(subtype: %w[threshold vo2_max]).order(:scheduled_on)
    expect(intensity_workouts.map(&:variation_key)).to eq(
      intensity_workouts.map { |workout| preview_by_date.fetch(workout.scheduled_on).variation_key })
    expect(intensity_workouts.where(subtype: "threshold").pluck(:variation_key).first(5))
      .to eq(%w[standard broken progressive pyramid standard])
    expect(intensity_workouts.where(subtype: "vo2_max").pluck(:variation_key).first(5))
      .to eq(%w[standard micro_intervals hard_start descending standard])

    intensity_workouts.each do |workout|
      Planning::WorkoutBuilder.new(plan, date: workout.scheduled_on).call if workout.outline?
      expected = preview_by_date.fetch(workout.scheduled_on)
      workout.reload
      expect(workout).to be_structured
      expect(workout.variation_key).to eq(expected.variation_key)
      expect(workout.name).to eq(expected.name)
      expect(workout.workout_steps.map { |step| Workouts::StepDefinition.from(step).to_h })
        .to eq(expected.definition.steps.map(&:to_h))
    end

    horizon_endurance = plan.planned_workouts.structured.where(subtype: "endurance").order(:scheduled_on)
    expect(horizon_endurance).not_to be_empty
    expect(horizon_endurance.pluck(:variation_key)).to all(eq("stepped_pyramid"))
    future_endurance = plan.planned_workouts.outline.where(subtype: "endurance")
    expect(future_endurance.pluck(:variation_key)).to all(eq("sustained"))
  end
end
