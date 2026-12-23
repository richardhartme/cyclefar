class MigrateUncompletedRedistributedRecoveryWorkouts < ActiveRecord::Migration[8.1]
  LEGACY_VARIATION_KEY = "redistributed_recovery".freeze
  TARGET_VARIATION_KEY = "standard".freeze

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
    purpose = (context["maximum_level"] || context["return_ramp_stage"]) && workout.purpose.present? ? workout.purpose : definition.purpose
    manual_level_override = context["generated_level"].present? && context["generated_level"] != definition.progression_level
    track_generation = !manual_level_override && (workout.structured? || context.key?("generated_tss"))

    workout.apply_definition(
      definition,
      metrics,
      structured: workout.structured?,
      track_generation: track_generation,
      purpose: purpose)
    workout.save!
  end
end
