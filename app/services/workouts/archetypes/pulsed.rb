module Workouts
  module Archetypes
    # Builds repeating base + 30s surge/burst blocks (Tempo surges, Sweet Spot bursts).
    class Pulsed
      include Support

      def initialize(subtype:, progression_level:, shortened: false)
        @subtype = subtype.to_sym
        @level = progression_level
        @shortened = shortened
      end

      def call
        rules = Training::Rules
        repetitions, minutes, recovery = ladder_entry(subtype: @subtype, level: @level, shortened: @shortened)
        cycle_minutes = (minutes % 4).zero? ? rules::SURGE_CYCLE_MINUTES[:divisible_by_four] : rules::SURGE_CYCLE_MINUTES[:default]
        surge_seconds = rules::SURGE_SECONDS
        base_seconds = cycle_minutes * 60 - surge_seconds
        spec = subtype_spec(rules)

        steps = []
        repetitions.times do |index|
          (minutes / cycle_minutes).times do
            steps << steady(spec[:base_label], base_seconds, spec[:base_target], "main", index + 1)
            steps << steady(spec[:surge_label], surge_seconds, spec[:surge_target], "main", index + 1)
          end
          steps << recovery_step(recovery * 60) if index < repetitions - 1
        end

        Result.new(
          steps: steps.freeze,
          name_suffix: "#{spec[:name_prefix]} #{repetitions}x#{minutes}".freeze,
          summary: "#{repetitions} x #{minutes} min #{spec[:summary_phrase]} every #{cycle_minutes} min, #{recovery} min recovery between blocks".freeze)
      end

      private

      def subtype_spec(rules)
        case @subtype
        when :tempo
          {
            base_label: "Tempo base",
            surge_label: "Tempo surge",
            base_target: rules::TEMPO_SURGE_TARGETS[:base],
            surge_target: rules::TEMPO_SURGE_TARGETS[:surge],
            name_prefix: "Surges",
            summary_phrase: "tempo with #{rules::SURGE_SECONDS} sec surges"
          }
        when :sweet_spot
          {
            base_label: "Sweet Spot base",
            surge_label: "Threshold burst",
            base_target: rules::SWEET_SPOT_BURST_TARGETS[:base],
            surge_target: rules::SWEET_SPOT_BURST_TARGETS[:burst],
            name_prefix: "Bursts",
            summary_phrase: "sweet spot with #{rules::SURGE_SECONDS} sec threshold bursts"
          }
        else
          raise ArgumentError, "unsupported pulsed archetype subtype: #{@subtype}"
        end
      end
    end
  end
end
