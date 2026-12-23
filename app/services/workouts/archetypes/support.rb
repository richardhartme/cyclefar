module Workouts
  module Archetypes
    # Shared step constructors and formatting helpers for structural archetype builders.
    module Support
      Result = Data.define(:steps, :name_suffix, :summary)

      private

      def steady(label, seconds, target, group, iteration = nil)
        StepDefinition.new(
          kind: "steady",
          label: label,
          duration_seconds: seconds,
          target_low_pct_ftp: target[0],
          target_high_pct_ftp: target[1],
          group_key: group,
          group_iteration: iteration)
      end

      def ramp(label, seconds, start_target, end_target, group, iteration = nil)
        StepDefinition.new(
          kind: "ramp",
          label: label,
          duration_seconds: seconds,
          target_low_pct_ftp: start_target[0],
          target_high_pct_ftp: start_target[1],
          end_target_low_pct_ftp: end_target[0],
          end_target_high_pct_ftp: end_target[1],
          group_key: group,
          group_iteration: iteration)
      end

      def recovery_step(seconds, label: "Recovery between efforts")
        steady(label, seconds, Training::Rules::TARGETS[:easy], "recovery")
      end

      def format_minutes(seconds)
        if (seconds % 60).zero?
          (seconds / 60).to_s
        else
          format("%.1f", seconds / 60.0)
        end
      end

      def ladder_entry
        rules = Training::Rules
        @shortened ? rules::SHORT_MAIN_SETS.fetch(@subtype) : rules::LADDERS.fetch(@subtype).fetch(@level - 1)
      end

      def upper_threshold?
        @subtype == :threshold && !@shortened && @level >= Training::Rules::UPPER_THRESHOLD_LEVEL
      end

      def base_target
        rules = Training::Rules
        upper_threshold? ? rules::UPPER_THRESHOLD_TARGET : rules::TARGETS.fetch(@subtype)
      end

      def over_under_cycle
        Training::Rules::OVER_UNDER_CYCLES.fetch(@shortened ? 0 : @level - 1)
      end
    end
  end
end
