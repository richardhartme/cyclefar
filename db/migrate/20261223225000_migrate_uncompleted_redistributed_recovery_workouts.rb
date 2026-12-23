class MigrateUncompletedRedistributedRecoveryWorkouts < ActiveRecord::Migration[8.1]
  LEGACY_VARIATION_KEY = "redistributed_recovery".freeze
  TARGET_VARIATION_KEY = "standard".freeze
  GENERATED_TSS_TOLERANCE = 0.01

  def up
    reset_model_columns!

    PlannedWorkout.transaction do
      target_workouts.find_each do |workout|
        rebuild_workout!(workout)
      end
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Migrated standard workouts cannot be distinguished from original standard workouts"
  end

  private

  def reset_model_columns!
    [ RiderProfile, TrainingPlan, PlanPhase, PlannedWorkout, WorkoutStep ].each(&:reset_column_information)
  end

  def target_workouts
    PlannedWorkout
      .where.not(status: :completed)
      .where(kind: "workout", subtype: Training::Rules::INTENSITY_SUBTYPES, variation_key: LEGACY_VARIATION_KEY)
      .includes(:plan_phase, :workout_steps, training_plan: { user: :rider_profile })
  end

  def rebuild_workout!(workout)
    plan = workout.training_plan
    definition = Workouts::DefinitionFactory.for(plan).for_workout(workout, variation_key: TARGET_VARIATION_KEY)
    metrics = Metrics::WorkoutCalculator.new(steps: definition.steps, ftp_watts: plan.ftp_watts_for_planning).call
    context = workout.generation_context

    # Taper and illness re-entry workouts carry phase-specific purpose copy that
    # DefinitionFactory does not reproduce; keep it when present.
    purpose = (context["maximum_level"] || context["return_ramp_stage"]) && workout.purpose.present? ? workout.purpose : definition.purpose

    workout.apply_definition(
      definition,
      metrics,
      structured: workout.structured?,
      track_generation: track_generation_for?(workout, definition, context),
      purpose: purpose)
    workout.save!
  end

  # Only refresh generated_level/generated_tss for engine-generated workouts
  # that have not been manually overridden (Harder/Easier/Longer/Shorter).
  # Preserving pre-override baselines prevents manual choices from inflating
  # future generated weekly load limits, and avoids stamping tracking metadata
  # onto manually added workouts.
  def track_generation_for?(workout, definition, context)
    return false unless context.key?("generated_tss")
    return false if context["generated_level"].present? && context["generated_level"] != definition.progression_level

    workout.estimated_tss.present? && (workout.estimated_tss.to_f - context["generated_tss"].to_f).abs < GENERATED_TSS_TOLERANCE
  end
end
