require "rails_helper"

RSpec.describe "Deterministic archetype cycling across replanning and completed immutability", type: :service do
  let(:user) { create(:user) }
  let(:start) { Date.new(2026, 9, 7) }

  before { travel_to start }

  def build_plan(weeks: 8, slots: nil)
    slots ||= {
      "1" => { enabled: "1", weekday: "1", duration_minutes: "90", intent: "threshold" },
      "3" => { enabled: "1", weekday: "3", duration_minutes: "90", intent: "endurance" },
      "5" => { enabled: "1", weekday: "5", duration_minutes: "90", intent: "vo2_max" }
    }
    config = Planning::PlanConfiguration.new(
      goal: "increase_ftp",
      discipline: "road",
      starts_on: start,
      duration_mode: "custom",
      custom_duration_weeks: weeks,
      ftp_watts: 260,
      include_base: false,
      progression_mode: "continuous",
      availability: slots)
    Planning::PlanCreator.new(config, user: user).create!
  end

  def snapshot(workout)
    [
      workout.reload.attributes,
      workout.workout_steps.reload.order(:position).map(&:attributes),
      workout.workout_feedback&.reload&.attributes
    ]
  end

  it "PLN-021 cycles intensity archetypes deterministically after an availability change without mutating completed workouts" do
    plan = build_plan
    first_threshold = plan.planned_workouts.where(subtype: "threshold").order(:scheduled_on).first!
    second_threshold = plan.planned_workouts.where(subtype: "threshold").order(:scheduled_on).second!
    expect(second_threshold.variation_key).to eq("broken")

    travel_to second_threshold.scheduled_on
    Adaptations::CompletionRecorder.new(workout: first_threshold, rpe: 8, completion_quality: :as_planned).call
    Adaptations::CompletionRecorder.new(workout: second_threshold, rpe: 8, completion_quality: :as_planned).call
    completed_snapshots = [ first_threshold, second_threshold ].map { |workout| snapshot(workout) }

    new_slots = [
      { weekday: 2, duration_minutes: 90, intent: "sweet_spot" },
      { weekday: 4, duration_minutes: 90, intent: "threshold" },
      { weekday: 6, duration_minutes: 90, intent: "tempo" }
    ]
    change_from = second_threshold.scheduled_on + 7
    Planning::AvailabilityChanger.new(plan: plan, slots: new_slots, effective_from: change_from, scope: :from_date).apply!

    expect([ first_threshold, second_threshold ].map { |workout| snapshot(workout) }).to eq(completed_snapshots)

    replanned = plan.planned_workouts.where("scheduled_on >= ?", change_from).order(:scheduled_on)
    %w[sweet_spot threshold tempo].each do |subtype|
      keys = Workouts::Variations.keys_for(subtype)
      items = replanned.where(subtype: subtype).to_a
      expect(items.length).to be >= keys.length
      start_index = keys.index(items.first.variation_key)
      expected = items.each_index.map { |offset| keys[(start_index + offset) % keys.length] }
      expect(items.map(&:variation_key)).to eq(expected)
    end
  end

  it "PLN-021 preserves completed non-standard archetype workouts across illness time off, return ramp and material-change replans" do
    plan = build_plan(weeks: 10)
    completed_standard = plan.planned_workouts.where(subtype: "threshold").order(:scheduled_on).first!
    completed_broken = plan.planned_workouts.where(subtype: "threshold").order(:scheduled_on).second!
    completed_micro = plan.planned_workouts.where(subtype: "vo2_max").order(:scheduled_on).second!
    expect(completed_broken.variation_key).to eq("broken")
    expect(completed_micro.variation_key).to eq("micro_intervals")

    travel_to completed_micro.scheduled_on
    [ completed_standard, completed_broken, completed_micro ].each do |workout|
      Adaptations::CompletionRecorder.new(workout: workout, rpe: 8, completion_quality: :as_planned).call
    end
    before_snapshots = [ completed_standard, completed_broken, completed_micro ].map { |workout| snapshot(workout) }

    break_start = completed_micro.scheduled_on + 3
    Planning::TimeOffPlanner.new(plan: plan).add!(
      starts_on: break_start,
      ends_on: break_start + 2,
      reason: :illness,
      return_ramp_days: 14)

    expect([ completed_standard, completed_broken, completed_micro ].map { |workout| snapshot(workout) }).to eq(before_snapshots)

    stage_three_tempos = plan.planned_workouts.where(subtype: "tempo").select do |workout|
      workout.generation_context["return_ramp_stage"] == 3
    end
    expect(stage_three_tempos).not_to be_empty
    expect(stage_three_tempos.map(&:variation_key)).to all(eq("standard"))

    travel_to break_start + 18
    Planning::WorkoutBuilder.new(plan, date: Date.current).call
    source = plan.planned_workouts.structured.planned.where("scheduled_on >= ?", Date.current).order(:scheduled_on).first!
    Workouts::ManualEditor.new(source).apply!(action: :change, subtype: :recovery, duration_minutes: 45)
    proposal = Planning::MaterialChangeProposal.new(source).replace!(material_change: true)
    source_snapshot = snapshot(source)
    Adaptations::ProposalApplier.new(proposal).accept!

    expect([ completed_standard, completed_broken, completed_micro ].map { |workout| snapshot(workout) }).to eq(before_snapshots)
    expect(snapshot(source)).to eq(source_snapshot)
  end
end
