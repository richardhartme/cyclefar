module Workouts
  # Builds aerobic/endurance main set segments with variations (steady, alternating, undulating, progressive, stepped pyramid).
  class AerobicSetBuilder
    Definition = Data.define(:steps, :summary)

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
      band = rules::TARGETS[:recovery].join("–")
      case @variation_key
      when "steady"
        Definition.new(
          steps: [ steady(@duration, rules::TARGETS[:recovery]) ].freeze,
          summary: "Easy steady riding at #{band}% FTP".freeze)
      when "gentle_ramp"
        Definition.new(
          steps: [ ramp("Gentle recovery progression", @duration, rules::RECOVERY_RAMP_START, rules::RECOVERY_RAMP_END) ].freeze,
          summary: "Gentle recovery ramp within #{band}% FTP".freeze)
      else
        raise ArgumentError, "unsupported variation key"
      end
    end

    def build_endurance
      rules = Training::Rules
      low = rules::ENDURANCE_LOW_TARGET.join("–")
      high = rules::ENDURANCE_HIGH_TARGET.join("–")
      case @variation_key
      when "sustained"
        Definition.new(
          steps: [ steady(@duration, rules::ENDURANCE_STEADY_TARGET) ].freeze,
          summary: "Steady endurance at #{rules::ENDURANCE_STEADY_TARGET.join('–')}% FTP".freeze)
      when "alternating"
        Definition.new(
          steps: build_oscillating_endurance,
          summary: "Alternating low/high endurance at #{low} / #{high}% FTP".freeze)
      when "undulating"
        Definition.new(
          steps: build_oscillating_endurance,
          summary: "Undulating endurance between #{low} and #{high}% FTP".freeze)
      when "progressive"
        Definition.new(
          steps: [ ramp("Progressive endurance", @duration, rules::ENDURANCE_LOW_TARGET, rules::ENDURANCE_HIGH_TARGET) ].freeze,
          summary: "Progressive endurance from #{low}% to #{high}% FTP".freeze)
      when "stepped_pyramid"
        Definition.new(
          steps: build_stepped_pyramid,
          summary: "Stepped endurance pyramid through #{rules::ENDURANCE_LOW_TARGET[0]}–#{rules::ENDURANCE_HIGH_TARGET[1]}% FTP".freeze)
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
          ramp(index.even? ? "Rising endurance" : "Falling endurance", seconds, start_target, end_target)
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

    def ramp(label, seconds, start_target, end_target, group = "main")
      StepDefinition.new(
        kind: "ramp",
        label: label,
        duration_seconds: seconds,
        target_low_pct_ftp: start_target[0],
        target_high_pct_ftp: start_target[1],
        end_target_low_pct_ftp: end_target[0],
        end_target_high_pct_ftp: end_target[1],
        group_key: group)
    end
  end
end
