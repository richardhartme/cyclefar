module Workouts
  module Archetypes
    # Builds non-standard VO2 Max structural archetypes (TRAINING_ENGINE.md §14.1).
    class Vo2Max < Base
      def call
        case @variation_key
        when "micro_intervals" then build_micro_intervals
        when "hard_start" then build_hard_start
        when "descending" then build_descending
        else
          raise ArgumentError, "unsupported VO2 Max archetype: #{@variation_key}"
        end
      end

      private

      def build_micro_intervals
        rules = Training::Rules
        spec = @shortened ? rules::SHORT_VO2_MICRO_INTERVALS : rules::VO2_MICRO_INTERVALS.fetch(@level - 1)
        sets = spec.fetch(:sets)
        reps = spec.fetch(:reps)
        on_target = spec.fetch(:target)
        recovery_seconds = spec.fetch(:recovery_seconds)

        steps = []
        sets.times do |set_index|
          reps.times do |rep_index|
            steps << steady("VO2 60s on", rules::VO2_MICRO_ON_SECONDS, on_target, "main", set_index + 1)
            if rep_index < reps - 1
              steps << steady("VO2 30s off", rules::VO2_MICRO_OFF_SECONDS, rules::VO2_MICRO_OFF_TARGET, "recovery")
            end
          end
          steps << recovery_step(recovery_seconds) if set_index < sets - 1
        end

        Result.new(
          steps: steps.freeze,
          name_suffix: "60/30s (#{sets}x#{reps})".freeze,
          summary: "#{sets} x (#{reps} x 60 sec on / 30 sec off), #{format_minutes(recovery_seconds)} min recovery between sets".freeze)
      end

      def build_hard_start
        rules = Training::Rules
        repetitions, minutes, recovery = ladder_entry
        interval_seconds = minutes * 60
        config = rules::VO2_HARD_START
        base_low, base_high = rules::VO2_TARGETS.fetch(interval_seconds)
        surge_seconds = interval_seconds <= config.fetch(:short_interval_seconds) ? config.fetch(:short_surge_seconds) : config.fetch(:long_surge_seconds)
        settle_seconds = interval_seconds - surge_seconds
        surge_target = [
          [ base_low + config.fetch(:surge_delta), config.fetch(:surge_low_cap) ].min,
          [ base_high + config.fetch(:surge_delta), config.fetch(:surge_high_cap) ].min
        ]
        settle_target = [ base_low + config.fetch(:settle_delta), base_high + config.fetch(:settle_delta) ]

        steps = []
        repetitions.times do |index|
          steps << steady("VO2 hard start", surge_seconds, surge_target, "main", index + 1)
          steps << steady("VO2 settle", settle_seconds, settle_target, "main", index + 1)
          steps << recovery_step(recovery * 60) if index < repetitions - 1
        end

        Result.new(
          steps: steps.freeze,
          name_suffix: "Hard-Start #{repetitions}x#{minutes}".freeze,
          summary: "#{repetitions} x #{minutes} min (#{surge_seconds} sec hard start + settle), #{recovery} min recovery between blocks".freeze)
      end

      def build_descending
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

      def descending_target(duration_seconds)
        Training::Rules::VO2_DESCENDING_TARGET_BANDS.find { |max_seconds, _| duration_seconds <= max_seconds }.last
      end
    end
  end
end
