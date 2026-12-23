module Workouts
  # Builds aerobic/endurance main set segments with variations (steady, alternating, undulating, progressive, stepped pyramid).
  class AerobicSetBuilder
    def initialize(subtype:, duration_seconds:, variation_key:)
      @subtype = subtype.to_sym
      @duration = duration_seconds
      @variation_key = variation_key
    end

    def call
      return build_recovery if @subtype == :recovery

      build_endurance
    end

    private

    def build_recovery
      rules = Training::Rules
      if @variation_key == "steady"
        [ steady(@duration, rules::TARGETS[:recovery]) ].freeze
      else
        [ StepDefinition.new(
          kind: "ramp",
          label: "Gentle recovery progression",
          duration_seconds: @duration,
          target_low_pct_ftp: rules::RECOVERY_RAMP_START[0],
          target_high_pct_ftp: rules::RECOVERY_RAMP_START[1],
          end_target_low_pct_ftp: rules::RECOVERY_RAMP_END[0],
          end_target_high_pct_ftp: rules::RECOVERY_RAMP_END[1],
          group_key: "main") ].freeze
      end
    end

    def build_endurance
      rules = Training::Rules
      case @variation_key
      when "sustained"
        [ steady(@duration, rules::ENDURANCE_STEADY_TARGET) ].freeze
      when "progressive"
        [ StepDefinition.new(
          kind: "ramp",
          label: "Progressive endurance",
          duration_seconds: @duration,
          target_low_pct_ftp: rules::ENDURANCE_LOW_TARGET[0],
          target_high_pct_ftp: rules::ENDURANCE_LOW_TARGET[1],
          end_target_low_pct_ftp: rules::ENDURANCE_HIGH_TARGET[0],
          end_target_high_pct_ftp: rules::ENDURANCE_HIGH_TARGET[1],
          group_key: "main") ].freeze
      when "stepped_pyramid"
        build_stepped_pyramid
      when "alternating", "undulating"
        build_oscillating_endurance
      else
        raise ArgumentError, "unsupported variation key"
      end
    end

    def build_stepped_pyramid
      rules = Training::Rules
      blocks = [
        [ "Low endurance", rules::ENDURANCE_LOW_TARGET ],
        [ "Mid endurance", rules::ENDURANCE_MID_TARGET ],
        [ "Upper endurance", rules::ENDURANCE_HIGH_TARGET ],
        [ "Mid endurance", rules::ENDURANCE_MID_TARGET ],
        [ "Low endurance", rules::ENDURANCE_LOW_TARGET ]
      ]
      units, remainder = (@duration / rules::MINIMUM_STEP_SECONDS).divmod(blocks.length)
      extras = rules::ENDURANCE_PYRAMID_REMAINDERS.fetch(remainder)
      blocks.each_with_index.map do |(label, target), index|
        seconds = (units + extras[index]) * rules::MINIMUM_STEP_SECONDS
        steady(seconds, target).with(label: label)
      end.freeze
    end

    def build_oscillating_endurance
      rules = Training::Rules
      count = [ @duration / (2 * rules::ENDURANCE_BLOCK_SECONDS), 1 ].max * 2
      units, remainder = (@duration / rules::MINIMUM_STEP_SECONDS).divmod(count)
      Array.new(count) do |index|
        seconds = (units + (index < remainder ? 1 : 0)) * rules::MINIMUM_STEP_SECONDS
        low = rules::ENDURANCE_LOW_TARGET
        high = rules::ENDURANCE_HIGH_TARGET
        start_target, end_target = index.even? ? [ low, high ] : [ high, low ]
        if @variation_key == "alternating"
          steady(seconds, start_target).with(label: index.even? ? "Low endurance" : "High endurance")
        else
          steady(seconds, start_target).with(
            kind: "ramp",
            label: index.even? ? "Rising endurance" : "Falling endurance",
            end_target_low_pct_ftp: end_target[0],
            end_target_high_pct_ftp: end_target[1])
        end
      end.freeze
    end

    def steady(seconds, target, group = "main")
      StepDefinition.new(
        kind: "steady",
        label: group == "main" ? Training::Rules::SUBTYPE_NAMES.fetch(@subtype) : "Easy between blocks",
        duration_seconds: seconds,
        target_low_pct_ftp: target[0],
        target_high_pct_ftp: target[1],
        group_key: group)
    end
  end
end
