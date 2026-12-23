module Workouts
  module Archetypes
    # Builds Over-Unders tight 1:1 alternating minute blocks (TRAINING_ENGINE.md §14.1).
    class TightOverUnder < Base
      def call
        rules = Training::Rules
        repetitions, minutes, recovery = ladder_entry
        segment_seconds = rules::OVER_UNDER_TIGHT_SEGMENT_SECONDS
        under_target = rules::OVER_UNDER_TIGHT_TARGETS.fetch(:under)
        over_target = rules::OVER_UNDER_TIGHT_TARGETS.fetch(:over)

        steps = []
        repetitions.times do |index|
          minutes.times do |minute_index|
            if minute_index.even?
              steps << steady("Under", segment_seconds, under_target, "main", index + 1)
            else
              steps << steady("Over", segment_seconds, over_target, "main", index + 1)
            end
          end
          steps << recovery_step(recovery * 60) if index < repetitions - 1
        end

        Result.new(
          steps: steps.freeze,
          name_suffix: "1:1 #{repetitions}x#{minutes}".freeze,
          summary: "#{repetitions} x #{minutes} min (1 min under / 1 min over), #{recovery} min recovery between blocks".freeze)
      end
    end
  end
end
