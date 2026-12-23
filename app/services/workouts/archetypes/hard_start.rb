module Workouts
  module Archetypes
    # Builds VO2 Max hard-start intervals that surge then settle (TRAINING_ENGINE.md §14.1).
    class HardStart < Base
      def call
        rules = Training::Rules
        repetitions, minutes, recovery = ladder_entry
        interval_seconds = minutes * 60
        config = rules::VO2_HARD_START
        base_low, base_high = rules::VO2_TARGETS.fetch(interval_seconds)
        surge_seconds = interval_seconds <= config.fetch(:short_interval_seconds) ? config.fetch(:short_surge_seconds) : config.fetch(:long_surge_seconds)
        settle_seconds = interval_seconds - surge_seconds
        surge_target = [
          [ base_low + config.fetch(:surge_delta), config.fetch(:surge_low_cap) ].min,
          [ base_high + config.fetch(:surge_delta), config.fetch(:surge_high_cap) ].min
        ]
        settle_target = [ base_low + config.fetch(:settle_delta), base_high + config.fetch(:settle_delta) ]

        steps = []
        repetitions.times do |index|
          steps << steady("VO2 hard start", surge_seconds, surge_target, "main", index + 1)
          steps << steady("VO2 settle", settle_seconds, settle_target, "main", index + 1)
          steps << recovery_step(recovery * 60) if index < repetitions - 1
        end

        Result.new(
          steps: steps.freeze,
          name_suffix: "Hard-Start #{repetitions}x#{minutes}".freeze,
          summary: "#{repetitions} x #{minutes} min (#{surge_seconds} sec hard start + settle), #{recovery} min recovery between blocks".freeze)
      end
    end
  end
end
