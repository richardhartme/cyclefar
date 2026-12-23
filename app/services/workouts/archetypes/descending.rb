module Workouts
  module Archetypes
    # Builds VO2 Max descending duration blocks with duration-banded targets (TRAINING_ENGINE.md §14.1).
    class Descending < Base
      def call
        rules = Training::Rules
        spec = @shortened ? rules::SHORT_VO2_DESCENDING : rules::VO2_DESCENDING_LADDERS.fetch(@level - 1)
        blocks_seconds = spec.fetch(:blocks_seconds)
        recovery_seconds = spec.fetch(:recovery_seconds)

        steps = []
        blocks_seconds.each_with_index do |seconds, index|
          steps << steady(rules::SUBTYPE_NAMES.fetch(:vo2_max), seconds, descending_target(seconds), "main", index + 1)
          steps << recovery_step(recovery_seconds) if index < blocks_seconds.length - 1
        end

        sequence = blocks_seconds.map { |seconds| format_minutes(seconds) }.join("-")
        Result.new(
          steps: steps.freeze,
          name_suffix: "Descending #{sequence}".freeze,
          summary: "#{sequence} min descending intervals, #{format_minutes(recovery_seconds)} min recovery between blocks".freeze)
      end

      private

      def descending_target(duration_seconds)
        Training::Rules::VO2_DESCENDING_TARGET_BANDS.find { |max_seconds, _| duration_seconds <= max_seconds }.last
      end
    end
  end
end
