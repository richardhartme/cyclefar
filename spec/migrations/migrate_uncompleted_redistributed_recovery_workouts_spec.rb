require "rails_helper"
require Rails.root.join("db/migrate/20261223225000_migrate_uncompleted_redistributed_recovery_workouts")

RSpec.describe MigrateUncompletedRedistributedRecoveryWorkouts do
  def build_legacy_workout(plan:, phase:, scheduled_on:, subtype: :threshold, duration_minutes: 60,
    progression_level: 3, variation_key: "redistributed_recovery", detail_status: :structured,
    status: :planned, load_adjustments: {}, generation_context: {}, purpose: nil,
    track_generation: detail_status == :structured)
    definition = Workouts::DefinitionFactory.for(plan).build(
      kind: "workout",
      subtype: subtype,
      duration_minutes: duration_minutes,
      progression_level: progression_level,
      variation_key: variation_key,
      phase: phase.kind,
      load_adjustments: load_adjustments)
    metrics = Metrics::WorkoutCalculator.new(steps: definition.steps, ftp_watts: plan.ftp_watts_for_planning).call
    workout = plan.planned_workouts.build(
      plan_phase: phase,
      scheduled_on: scheduled_on,
      kind: :workout,
      intent: :intervals,
      status: status)
    extra = { generation_context: generation_context }
    extra[:purpose] = purpose if purpose
    workout.apply_definition(
      definition,
      metrics,
      structured: detail_status == :structured,
      track_generation: track_generation,
      baseline_level: (progression_level if track_generation),
      **extra)
    workout.save!
    workout
  end

  def expect_metrics_to_match(workout, expected_metrics)
    expect(workout.estimated_np_watts.to_f).to be_within(0.001).of(expected_metrics.estimated_np_watts)
    expect(workout.estimated_if.to_f).to be_within(0.0001).of(expected_metrics.estimated_if)
    expect(workout.estimated_tss.to_f).to be_within(0.001).of(expected_metrics.estimated_tss)
    expect(workout.estimated_work_kj.to_f).to be_within(0.001).of(expected_metrics.estimated_work_kj)
  end

  it "rebuilds an uncompleted planned structured redistributed_recovery workout onto standard" do
    profile = create(:rider_profile, ftp_watts: 260)
    plan = create(:training_plan, user: profile.user, initial_ftp_watts: 260)
    phase = create(:plan_phase, training_plan: plan, kind: :build, starts_on: plan.starts_on, ends_on: plan.ends_on, position: 1)
    workout = build_legacy_workout(plan: plan, phase: phase, scheduled_on: plan.starts_on + 2)
    expect(workout.workout_steps.map(&:label)).to include("Easy after main set")

    ActiveRecord::Migration.suppress_messages { described_class.new.up }

    workout.reload
    steps = workout.workout_steps.reload
    expect(workout).to have_attributes(
      variation_key: "standard",
      kind: "workout",
      subtype: "threshold",
      duration_minutes: 60,
      progression_level: 3,
      detail_status: "structured",
      status: "planned",
      name: "Threshold 4x8",
      purpose: "Build phase. Develops sustained power near FTP.")
    expect(steps.sum(&:duration_seconds)).to eq(3600)
    expect(steps.map(&:label)).not_to include("Easy after main set")
    recovery_steps = steps.select { |step| step.group_key == "recovery" }
    expect(recovery_steps.map(&:duration_seconds)).to eq([ 240, 240, 240 ])
    recalculated = Metrics::WorkoutCalculator.new(steps: steps, ftp_watts: 260).call
    expect_metrics_to_match(workout, recalculated)
    expect(workout.generation_context["generated_level"]).to eq(3)
    expect(workout.generation_context["generated_tss"].to_f).to be_within(0.001).of(recalculated.estimated_tss)
    expect(workout.generation_context["baseline_level"]).to eq(3)
    expect(workout).to be_valid
  end

  it "updates outline redistributed_recovery workouts without adding steps and keeps them valid" do
    profile = create(:rider_profile, ftp_watts: 280)
    plan = create(:training_plan, user: profile.user, initial_ftp_watts: 280)
    phase = create(:plan_phase, training_plan: plan, kind: :base, starts_on: plan.starts_on, ends_on: plan.ends_on, position: 1)
    outline = build_legacy_workout(
      plan: plan,
      phase: phase,
      scheduled_on: plan.starts_on + 21,
      subtype: :sweet_spot,
      duration_minutes: 75,
      progression_level: 2,
      detail_status: :outline,
      generation_context: { "maximum_level" => 4 })

    ActiveRecord::Migration.suppress_messages { described_class.new.up }

    outline.reload
    expected_definition = Workouts::DefinitionFactory.for(plan).build(
      kind: "workout",
      subtype: :sweet_spot,
      duration_minutes: 75,
      progression_level: 2,
      variation_key: "standard",
      phase: "base")
    expected_metrics = Metrics::WorkoutCalculator.new(steps: expected_definition.steps, ftp_watts: 280).call
    expect(outline).to have_attributes(
      variation_key: "standard",
      detail_status: "outline",
      status: "planned",
      subtype: "sweet_spot",
      duration_minutes: 75,
      progression_level: 2,
      name: "Sweet Spot 3x10")
    expect(outline.workout_steps.reload).to be_empty
    expect_metrics_to_match(outline, expected_metrics)
    expect(outline.generation_context).to eq("maximum_level" => 4)
    expect(outline).to be_valid
  end

  it "rebuilds missed structured and outline redistributed_recovery workouts while keeping missed status" do
    profile = create(:rider_profile, ftp_watts: 250)
    plan = create(:training_plan, user: profile.user, initial_ftp_watts: 250)
    phase = create(:plan_phase, training_plan: plan, kind: :build, starts_on: plan.starts_on, ends_on: plan.ends_on, position: 1)
    missed_structured = build_legacy_workout(
      plan: plan,
      phase: phase,
      scheduled_on: plan.starts_on + 1,
      subtype: :vo2_max,
      duration_minutes: 60,
      progression_level: 2,
      detail_status: :structured,
      status: :missed)
    missed_outline = build_legacy_workout(
      plan: plan,
      phase: phase,
      scheduled_on: plan.starts_on + 3,
      subtype: :over_under,
      duration_minutes: 60,
      progression_level: 2,
      detail_status: :outline,
      status: :missed)

    ActiveRecord::Migration.suppress_messages { described_class.new.up }

    missed_structured.reload
    missed_outline.reload
    expect(missed_structured).to have_attributes(
      variation_key: "standard",
      status: "missed",
      detail_status: "structured",
      subtype: "vo2_max",
      progression_level: 2,
      completed_at: nil,
      completed_ftp_watts: nil,
      completed_target_snapshot: nil)
    expect(missed_structured.workout_steps.reload.map(&:label)).not_to include("Easy after main set")
    expect(missed_structured.workout_steps.sum(&:duration_seconds)).to eq(3600)
    expect(missed_outline).to have_attributes(
      variation_key: "standard",
      status: "missed",
      detail_status: "outline",
      subtype: "over_under",
      progression_level: 2)
    expect(missed_outline.workout_steps.reload).to be_empty
  end

  it "preserves load_adjustments, custom purposes, and manual-edit generated_level baselines across subtypes" do
    profile = create(:rider_profile, ftp_watts: 260)
    plan = create(:training_plan, :event, user: profile.user, initial_ftp_watts: 260)
    taper = create(:plan_phase, training_plan: plan, kind: :taper, starts_on: plan.starts_on, ends_on: plan.ends_on, position: 1)
    tapered = build_legacy_workout(
      plan: plan,
      phase: taper,
      scheduled_on: plan.starts_on + 1,
      subtype: :tempo,
      duration_minutes: 60,
      progression_level: 3,
      load_adjustments: { "main_set_factor" => 0.65, "lower_targets" => true },
      generation_context: { "maximum_level" => 3 },
      purpose: "Taper session preserving sharpness.")
    reentry = build_legacy_workout(
      plan: plan,
      phase: taper,
      scheduled_on: plan.starts_on + 3,
      subtype: :tempo,
      duration_minutes: 45,
      progression_level: 1,
      load_adjustments: { "return_target_band" => [ 76, 85 ] },
      generation_context: { "return_ramp_stage" => 3, "maximum_level" => 1 },
      purpose: "Return-to-training stage 3 after illness.")
    manually_hardened = build_legacy_workout(
      plan: plan,
      phase: taper,
      scheduled_on: plan.starts_on + 5,
      subtype: :threshold,
      duration_minutes: 60,
      progression_level: 4)
    manually_hardened.update!(
      generation_context: manually_hardened.generation_context.merge("generated_level" => 3, "generated_tss" => 68.5))

    ActiveRecord::Migration.suppress_messages { described_class.new.up }

    tapered.reload
    expect(tapered).to have_attributes(
      variation_key: "standard",
      name: "Tempo tapered intervals",
      purpose: "Taper session preserving sharpness.",
      progression_level: 3,
      duration_minutes: 60)
    expect(tapered.generation_context["load_adjustments"]).to eq("main_set_factor" => 0.65, "lower_targets" => true)
    expect(tapered.generation_context["maximum_level"]).to eq(3)
    expect(tapered.workout_steps.reload.select { |s| s.group_key == "main" }.all? { |s| s.target_low_pct_ftp == s.target_high_pct_ftp }).to be(true)
    expect(tapered.workout_steps.map(&:label)).not_to include("Easy after main set")

    reentry.reload
    expect(reentry).to have_attributes(
      variation_key: "standard",
      purpose: "Return-to-training stage 3 after illness.",
      progression_level: 1,
      duration_minutes: 45)
    expect(reentry.generation_context["load_adjustments"]).to eq("return_target_band" => [ 76, 85 ])
    expect(reentry.generation_context["return_ramp_stage"]).to eq(3)
    expect(reentry.workout_steps.reload.select { |s| s.group_key == "main" }.all? { |s| s.target_low_pct_ftp >= 76 && s.target_high_pct_ftp <= 85 }).to be(true)

    manually_hardened.reload
    expect(manually_hardened.variation_key).to eq("standard")
    expect(manually_hardened.progression_level).to eq(4)
    expect(manually_hardened.generation_context["generated_level"]).to eq(3)
    expect(manually_hardened.generation_context["generated_tss"]).to eq(68.5)
  end

  it "preserves generated_tss baselines on manually Longer-edited workouts and leaves manually added workouts untracked" do
    profile = create(:rider_profile, ftp_watts: 260)
    plan = create(:training_plan, user: profile.user, initial_ftp_watts: 260)
    phase = create(:plan_phase, training_plan: plan, kind: :build, starts_on: plan.starts_on, ends_on: plan.ends_on, position: 1)

    manually_lengthened = build_legacy_workout(
      plan: plan,
      phase: phase,
      scheduled_on: plan.starts_on + 2,
      subtype: :threshold,
      duration_minutes: 60,
      progression_level: 3)
    original_generated_tss = manually_lengthened.generation_context.fetch("generated_tss")
    Workouts::ManualEditor.new(manually_lengthened).apply!(action: :longer)
    manually_lengthened.reload
    expect(manually_lengthened.duration_minutes).to eq(75)
    expect(manually_lengthened.variation_key).to eq("redistributed_recovery")
    expect(manually_lengthened.generation_context["generated_tss"]).to eq(original_generated_tss)

    manually_added = build_legacy_workout(
      plan: plan,
      phase: phase,
      scheduled_on: plan.starts_on + 4,
      subtype: :sweet_spot,
      duration_minutes: 60,
      progression_level: 1,
      generation_context: {},
      track_generation: false)
    expect(manually_added.generation_context).to eq({})

    ActiveRecord::Migration.suppress_messages { described_class.new.up }

    manually_lengthened.reload
    expect(manually_lengthened).to have_attributes(
      variation_key: "standard",
      duration_minutes: 75,
      progression_level: 3)
    expect(manually_lengthened.workout_steps.reload.map(&:label)).not_to include("Easy after main set")
    expect(manually_lengthened.generation_context["generated_level"]).to eq(3)
    expect(manually_lengthened.generation_context["generated_tss"]).to eq(original_generated_tss)
    expect(manually_lengthened.estimated_tss.to_f).not_to be_within(0.01).of(original_generated_tss.to_f)

    manually_added.reload
    expect(manually_added).to have_attributes(
      variation_key: "standard",
      subtype: "sweet_spot",
      duration_minutes: 60,
      progression_level: 1)
    expect(manually_added.workout_steps.reload.map(&:label)).not_to include("Easy after main set")
    expect(manually_added.generation_context).to eq({})
    expect(manually_added.generation_context).not_to have_key("generated_level")
    expect(manually_added.generation_context).not_to have_key("generated_tss")
  end

  it "never modifies completed redistributed_recovery workouts and keeps immutability triggers intact" do
    profile = create(:rider_profile, ftp_watts: 260)
    plan = create(:training_plan, user: profile.user, initial_ftp_watts: 260)
    phase = create(:plan_phase, training_plan: plan, kind: :build, starts_on: plan.starts_on, ends_on: plan.ends_on, position: 1)
    completed = build_legacy_workout(plan: plan, phase: phase, scheduled_on: plan.starts_on + 1)
    create(:workout_feedback, planned_workout: completed, rpe: 8, completion_quality: :as_planned)
    completed.reload.update!(
      status: :completed,
      completed_at: Time.zone.local(2026, 9, 8, 12),
      completed_ftp_watts: 260,
      completed_target_snapshot: {
        "steps" => completed.workout_steps.map { |step| { "position" => step.position, "low_watts" => 247, "high_watts" => 265 } },
        "estimated_np_watts" => completed.estimated_np_watts.to_f,
        "estimated_if" => completed.estimated_if.to_f,
        "estimated_tss" => completed.estimated_tss.to_f,
        "estimated_work_kj" => completed.estimated_work_kj.to_f
      })
    completed.reload
    workout_snapshot = completed.attributes
    steps_snapshot = completed.workout_steps.reload.map(&:attributes)
    feedback_snapshot = completed.workout_feedback.reload.attributes

    ActiveRecord::Migration.suppress_messages { described_class.new.up }

    expect(completed.reload.attributes).to eq(workout_snapshot)
    expect(completed.variation_key).to eq("redistributed_recovery")
    expect(completed.workout_steps.reload.map(&:attributes)).to eq(steps_snapshot)
    expect(completed.workout_steps.map(&:label)).to include("Easy after main set")
    expect(completed.workout_feedback.reload.attributes).to eq(feedback_snapshot)

    expect_database_rejection { PlannedWorkout.where(id: completed.id).update_all(variation_key: "standard") }
    expect_database_rejection { WorkoutStep.where(planned_workout_id: completed.id).delete_all }
  end

  it "leaves unrelated variations untouched, handles empty/repeated runs idempotently, and rejects down" do
    plan = create(:training_plan, :archived, initial_ftp_watts: 240)
    phase = create(:plan_phase, training_plan: plan, kind: :speciality, starts_on: plan.starts_on, ends_on: plan.ends_on, position: 1)
    unrelated_broken = build_legacy_workout(
      plan: plan,
      phase: phase,
      scheduled_on: plan.starts_on + 1,
      subtype: :threshold,
      variation_key: "broken")
    unrelated_endurance = create(:planned_workout, :structured, training_plan: plan, plan_phase: phase, scheduled_on: plan.starts_on + 2, variation_key: "sustained")
    unrelated_opener = create(:planned_workout, training_plan: plan, plan_phase: phase, scheduled_on: plan.starts_on + 3, kind: :opener, intent: :intervals, subtype: nil, duration_minutes: 30, variation_key: "activation")
    unrelated_snapshots = [ unrelated_broken, unrelated_endurance, unrelated_opener ].map { |row| [ row.reload.attributes, row.workout_steps.reload.map(&:attributes) ] }

    # Safe when zero matching rows exist.
    expect { ActiveRecord::Migration.suppress_messages { described_class.new.up } }.not_to raise_error

    legacy_archived = build_legacy_workout(
      plan: plan,
      phase: phase,
      scheduled_on: plan.starts_on + 4,
      subtype: :tempo,
      duration_minutes: 60,
      progression_level: 2)

    ActiveRecord::Migration.suppress_messages { described_class.new.up }

    legacy_archived.reload
    expect(legacy_archived.variation_key).to eq("standard")
    expect(legacy_archived.workout_steps.reload.map(&:label)).not_to include("Easy after main set")
    first_pass_snapshot = [ legacy_archived.attributes, legacy_archived.workout_steps.map(&:attributes) ]

    # Idempotent when run again.
    ActiveRecord::Migration.suppress_messages { described_class.new.up }

    expect([ legacy_archived.reload.attributes, legacy_archived.workout_steps.reload.map(&:attributes) ]).to eq(first_pass_snapshot)
    expect([ unrelated_broken, unrelated_endurance, unrelated_opener ].map { |row| [ row.reload.attributes, row.workout_steps.reload.map(&:attributes) ] }).to eq(unrelated_snapshots)
    expect { described_class.new.down }.to raise_error(ActiveRecord::IrreversibleMigration)
  end
end
