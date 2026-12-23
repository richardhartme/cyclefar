module Workouts
  module Archetypes
    # Splits each standard block into two equal halves with a brief easy float.
    class Broken
      include Support

      def initialize(subtype:, progression_level:, shortened: false)
        @subtype = subtype.to_sym
        @level = progression_level
        @shortened = shortened
      end

      def call
        rules = Training::Rules
        repetitions, minutes, recovery = ladder_entry(subtype: @subtype, level: @level, shortened: @shortened)
        half_seconds = minutes * 30
        float_seconds = float_duration_seconds(rules)
        inter_recovery_seconds = ((repetitions - 1) * recovery * 60 - repetitions * float_seconds) / (repetitions - 1)
        label = rules::SUBTYPE_NAMES.fetch(@subtype)
        target = base_target(subtype: @subtype, level: @level, shortened: @shortened)

        steps = []
        repetitions.times do |index|
          steps << steady(label, half_seconds, target, "main", index + 1)
          steps << recovery_step(float_seconds, label: "Brief recovery float")
          steps << steady(label, half_seconds, target, "main", index + 1)
          steps << recovery_step(inter_recovery_seconds) if index < repetitions - 1
        end

        half_display = format_minutes(half_seconds)
        Result.new(
          steps: steps.freeze,
          name_suffix: "Broken #{repetitions}x(2x#{half_display})".freeze,
          summary: "#{repetitions} x (2 x #{half_display} min with #{float_seconds} sec easy float), #{format_minutes(inter_recovery_seconds)} min recovery between sets".freeze)
      end

      private

      def float_duration_seconds(rules)
        if @subtype == :threshold && !@shortened && rules::THRESHOLD_LONG_FLOAT_LEVELS.include?(@level)
          rules::THRESHOLD_LONG_FLOAT_SECONDS
        else
          rules::BROKEN_FLOAT_SECONDS
        end
      end
    end
  end
end
