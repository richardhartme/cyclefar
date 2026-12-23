module Workouts
  module Archetypes
    # Builds symmetric duration pyramids (Tempo pyramid, Threshold pyramid).
    class Pyramid
      include Support

      def initialize(subtype:, progression_level:, shortened: false)
        @subtype = subtype.to_sym
        @level = progression_level
        @shortened = shortened
      end

      def call
        rules = Training::Rules
        table = rules::PYRAMID_MAIN_SETS.fetch(@subtype)
        entry = @shortened ? table.fetch(:short) : table.fetch(:levels).fetch(@level - 1)
        blocks = entry.fetch(:blocks)
        recovery_seconds = entry.fetch(:recovery_seconds)
        label = rules::SUBTYPE_NAMES.fetch(@subtype)
        target = base_target(subtype: @subtype, level: @level, shortened: @shortened)

        steps = []
        blocks.each_with_index do |block_minutes, index|
          steps << steady(label, block_minutes * 60, target, "main", index + 1)
          steps << recovery_step(recovery_seconds) if index < blocks.length - 1
        end

        sequence = blocks.join("-")
        Result.new(
          steps: steps.freeze,
          name_suffix: "Pyramid #{sequence}".freeze,
          summary: "#{sequence} min pyramid, #{format_minutes(recovery_seconds)} min recovery between blocks".freeze)
      end
    end
  end
end
