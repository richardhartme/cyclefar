require "rails_helper"

RSpec.describe IntervalsIcu::WorkoutSerializer, generated_workouts: true do
  it "ICU-001 serializes canonical percentage steps using supported workout-builder syntax" do
    workout = create(:planned_workout, :structured)
    step = workout.workout_steps.sole
    step.update!(kind: :ramp, label: "Build", target_low_pct_ftp: 45, target_high_pct_ftp: 55, end_target_low_pct_ftp: 65, end_target_high_pct_ftp: 75)

    payload = described_class.new(workout: workout, ftp_watts: 260).payload(external_id: "cyclefar-workout-#{workout.id}")

    expect(payload).to include(
      category: "WORKOUT",
      type: "Ride",
      indoor: true,
      start_date_local: "#{workout.scheduled_on}T00:00:00",
      external_id: "cyclefar-workout-#{workout.id}",
      moving_time: 3600,
      icu_ftp: 260
    )
    expect(payload[:description]).to eq("- Build 1h ramp 50-70%")
    expect(payload[:description]).not_to match(/\b\d{3}W\b/)
  end

  it "uses a percentage range for steady steps" do
    workout = create(:planned_workout, :structured)

    description = described_class.new(workout: workout, ftp_watts: 260).description

    expect(description).to eq("- Steady endurance 1h 60-70%")
  end

  it "ICU-001 serializes progressive and stepped_pyramid endurance workouts cleanly" do
    plan = create(:training_plan, starts_on: Date.new(2026, 10, 5), ends_on: Date.new(2026, 12, 27))
    phase = create(:plan_phase, training_plan: plan, starts_on: plan.starts_on, ends_on: plan.ends_on, kind: :base)

    progressive = generated_workout(
      plan: plan,
      phase: phase,
      date: plan.starts_on,
      subtype: :endurance,
      duration: 60,
      variation: "progressive")
    progressive_payload = described_class.new(workout: progressive, ftp_watts: 260).payload(external_id: "cyclefar-workout-#{progressive.id}")

    expect(progressive_payload).to include(name: "Endurance 60 min", moving_time: 3600)
    expect(progressive_payload[:description]).to eq(
      [
        "- Warm-up 8m ramp 50-68%",
        "- Progressive endurance 47m ramp 66-72%",
        "- Cool-down 5m ramp 58-45%"
      ].join("\n"))
    expect(progressive_payload[:description]).not_to match(/\b\d{3}W\b/)

    pyramid = generated_workout(
      plan: plan,
      phase: phase,
      date: plan.starts_on + 1,
      subtype: :endurance,
      duration: 60,
      variation: "stepped_pyramid")
    pyramid_payload = described_class.new(workout: pyramid, ftp_watts: 260).payload(external_id: "cyclefar-workout-#{pyramid.id}")

    expect(pyramid_payload).to include(name: "Endurance 60 min", moving_time: 3600)
    expect(pyramid_payload[:description]).to eq(
      [
        "- Warm-up 8m ramp 50-68%",
        "- Low endurance 9m30s 64-68%",
        "- Mid endurance 9m30s 67-71%",
        "- Upper endurance 9m 70-74%",
        "- Mid endurance 9m30s 67-71%",
        "- Low endurance 9m30s 64-68%",
        "- Cool-down 5m ramp 58-45%"
      ].join("\n"))
    expect(pyramid_payload[:description]).not_to match(/\b\d{3}W\b/)
  end
end
