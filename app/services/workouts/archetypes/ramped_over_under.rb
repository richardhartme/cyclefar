module Workouts
  module Archetypes
    # Builds Over-Unders ramped Under-to-Over / Over-to-Under blocks (TRAINING_ENGINE.md §14.1).
    class RampedOverUnder < Base
      def call
        rules = Training::Rules
        repetitions, minutes, recovery = ladder_entry
        under, over = over_under_cycle
        up_start, up_end = rules::OVER_UNDER_RAMPED_TARGETS.fetch(:under_to_over)
        down_start, down_end = rules::OVER_UNDER_RAMPED_TARGETS.fetch(:over_to_under)
        cycles = minutes / (under + over)

        steps = []
        repetitions.times do |index|
          cycles.times do
            steps << ramp("Under to Over", under * 60, up_start, up_end, "main", index + 1)
            steps << ramp("Over to Under", over * 60, down_start, down_end, "main", index + 1)
          end
          steps << recovery_step(recovery * 60) if index < repetitions - 1
        end

        Result.new(
          steps: steps.freeze,
          name_suffix: "Ramped #{repetitions}x#{minutes}".freeze,
          summary: "#{repetitions} x #{minutes} min ramped over-unders (#{under} min up / #{over} min down), #{recovery} min recovery between blocks".freeze)
      end
    end
  end
end
