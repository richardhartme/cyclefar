module Workouts
  module Archetypes
    # Builds VO2 Max 60/30s micro-interval sets (TRAINING_ENGINE.md §14.1).
    class MicroIntervals < Base
      def call
        rules = Training::Rules
        spec = @shortened ? rules::SHORT_VO2_MICRO_INTERVALS : rules::VO2_MICRO_INTERVALS.fetch(@level - 1)
        sets = spec.fetch(:sets)
        reps = spec.fetch(:reps)
        on_target = spec.fetch(:target)
        recovery_seconds = spec.fetch(:recovery_seconds)

        steps = []
        sets.times do |set_index|
          reps.times do |rep_index|
            steps << steady("VO2 60s on", rules::VO2_MICRO_ON_SECONDS, on_target, "main", set_index + 1)
            if rep_index < reps - 1
              steps << steady("VO2 30s off", rules::VO2_MICRO_OFF_SECONDS, rules::VO2_MICRO_OFF_TARGET, "recovery")
            end
          end
          steps << recovery_step(recovery_seconds) if set_index < sets - 1
        end

        Result.new(
          steps: steps.freeze,
          name_suffix: "60/30s (#{sets}x#{reps})".freeze,
          summary: "#{sets} x (#{reps} x 60 sec on / 30 sec off), #{format_minutes(recovery_seconds)} min recovery between sets".freeze)
      end
    end
  end
end
