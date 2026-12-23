module Workouts
  module Archetypes
    # Builds non-standard Over-Unders structural archetypes (TRAINING_ENGINE.md §14.1).
    class OverUnder < Base
      def call
        case @variation_key
        when "tight" then build_tight
        when "ramped" then build_ramped
        else
          raise ArgumentError, "unsupported Over-Unders archetype: #{@variation_key}"
        end
      end

      private

      def build_tight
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

      def build_ramped
        rules = Training::Rules
        repetitions, minutes, recovery = ladder_entry
        under, over = rules::OVER_UNDER_CYCLES.fetch(@shortened ? 0 : @level - 1)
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
