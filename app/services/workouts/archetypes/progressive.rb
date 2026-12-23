module Workouts
  module Archetypes
    # Builds progressive ramp blocks (Sweet Spot progressive, Threshold progressive).
    class Progressive < Base
      def call
        rules = Training::Rules
        repetitions, minutes, recovery = ladder_entry
        band = progressive_band(rules)
        label = "Progressive #{rules::SUBTYPE_NAMES.fetch(@subtype)}"

        steps = []
        repetitions.times do |index|
          steps << ramp(label, minutes * 60, band[:start], band[:finish], "main", index + 1)
          steps << recovery_step(recovery * 60) if index < repetitions - 1
        end

        Result.new(
          steps: steps.freeze,
          name_suffix: "Progressive #{repetitions}x#{minutes}".freeze,
          summary: "#{repetitions} x #{minutes} min progressive ramp, #{recovery} min recovery between blocks".freeze)
      end

      private

      def progressive_band(rules)
        rules::PROGRESSIVE_TARGETS.fetch(upper_threshold? ? :upper_threshold : @subtype)
      end
    end
  end
end
