module Workouts
  # Builds interval ladder main sets with work/recovery repetitions and variations.
  class MainSetBuilder
    include Archetypes::Support

    Definition = Data.define(:steps, :name_suffix, :summary, :progression_level, :shortened)

    ARCHETYPE_BUILDERS = {
      [ :tempo, "surges" ] => Archetypes::Pulsed,
      [ :tempo, "broken" ] => Archetypes::Broken,
      [ :tempo, "pyramid" ] => Archetypes::Pyramid,
      [ :sweet_spot, "bursts" ] => Archetypes::Pulsed,
      [ :sweet_spot, "progressive" ] => Archetypes::Progressive,
      [ :sweet_spot, "broken" ] => Archetypes::Broken,
      [ :threshold, "broken" ] => Archetypes::Broken,
      [ :threshold, "progressive" ] => Archetypes::Progressive,
      [ :threshold, "pyramid" ] => Archetypes::Pyramid,
      [ :vo2_max, "micro_intervals" ] => Archetypes::Vo2Max,
      [ :vo2_max, "hard_start" ] => Archetypes::Vo2Max,
      [ :vo2_max, "descending" ] => Archetypes::Vo2Max,
      [ :over_under, "tight" ] => Archetypes::OverUnder,
      [ :over_under, "ramped" ] => Archetypes::OverUnder
    }.freeze

    def initialize(subtype:, progression_level:, variation_key:, shortened: false, work_factor: 1.0)
      @subtype = subtype.to_sym
      @level = progression_level
      @variation_key = variation_key
      @shortened = shortened
      @work_factor = work_factor
    end

    def call
      built = if (builder = ARCHETYPE_BUILDERS[[ @subtype, @variation_key ]])
        builder.new(
          subtype: @subtype,
          progression_level: @level,
          variation_key: @variation_key,
          shortened: @shortened).call
      else
        build_standard
      end
      steps = @work_factor < 1 ? tapered_steps(built.steps) : built.steps
      Definition.new(
        steps: steps.freeze,
        name_suffix: built.name_suffix,
        summary: built.summary,
        progression_level: @level,
        shortened: @shortened)
    end

    private

    def build_standard
      rules = Training::Rules
      repetitions, minutes, recovery = ladder_entry
      steps = []
      repetitions.times do |index|
        steps.concat(work_steps(minutes, index + 1))
        if index < repetitions - 1
          seconds = recovery * 60
          seconds -= rules::VARIATION_RECOVERY_SHIFT_SECONDS if @variation_key == "redistributed_recovery" && index.zero?
          steps << recovery_step(seconds)
        end
      end
      # The redistributed recovery variation moves 30 seconds from the first recovery to after the final
      # effort. Work duration, work targets and total easy time remain identical.
      # It changes recovery distribution without a duration-boundary level jump.
      if @variation_key == "redistributed_recovery"
        steps << recovery_step(rules::VARIATION_RECOVERY_SHIFT_SECONDS).with(label: "Easy after main set")
      end
      summary = "#{repetitions} x #{minutes} min, #{recovery} min recovery between blocks"
      if @subtype == :over_under
        under, over = cycle
        summary += " (#{under} min under / #{over} min over)"
      end
      if @variation_key == "redistributed_recovery"
        shift = rules::VARIATION_RECOVERY_SHIFT_SECONDS
        summary += "; first recovery #{shift} sec shorter, #{shift} sec easy after main set"
      end
      Archetypes::Support::Result.new(
        steps: steps.freeze,
        name_suffix: "#{repetitions}x#{minutes}".freeze,
        summary: summary.freeze)
    end

    def tapered_steps(steps)
      work = steps.each_index.select { |index| steps[index].group_key == "main" }
      exact = work.to_h { |index| [ index, steps[index].duration_seconds * @work_factor / 30 ] }
      units = exact.transform_values { |value| [ value.floor, 1 ].max }
      # Distribute rounding across the main set; rounding every short over/under
      # segment upward would substantially overshoot the intended hard time.
      remaining = [ exact.values.sum.round - units.values.sum, 0 ].max
      work.sort_by { |index| [ -(exact[index] - exact[index].floor), index ] }.first(remaining).each { |index| units[index] += 1 }
      steps.each_with_index.map { |step, index| units.key?(index) ? step.with(duration_seconds: units[index] * 30) : step }
    end

    def work_steps(minutes, iteration)
      rules = Training::Rules
      if @subtype == :over_under
        under, over = cycle
        Array.new(minutes / (under + over)) do
          [ steady("Under", under * 60, rules::TARGETS[:under], "main", iteration),
            steady("Over", over * 60, rules::TARGETS[:over], "main", iteration) ]
        end.flatten
      else
        target = @subtype == :vo2_max ? rules::VO2_TARGETS.fetch(minutes * 60) : base_target
        [ steady(rules::SUBTYPE_NAMES.fetch(@subtype), minutes * 60, target, "main", iteration) ]
      end
    end

    def cycle
      Training::Rules::OVER_UNDER_CYCLES.fetch(@shortened ? 0 : @level - 1)
    end
  end
end
