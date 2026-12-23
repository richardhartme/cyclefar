module Planning
  # Prescribes future workouts for date ranges respecting availability and constraints.
  class FuturePrescriber
    attr_reader :slots

    # Re-prescribes +dates+ with the availability template that applies on each date.
    def self.replace_with_templates!(plan:, dates:, preserve_workout_ids: [])
      templates = plan.availability_templates.includes(:availability_slots).to_a
      future_dates = dates.select { |date| date >= Date.current && date.between?(plan.starts_on, plan.ends_on) }
      dates_by_template = future_dates.group_by do |date|
        template = AvailabilityTemplate.for_date(templates, date)
        raise ArgumentError, "No availability template applies on #{date.to_fs(:long)}" unless template

        template
      end
      dates_by_template.each do |template, template_dates|
        new(plan: plan, slots: template.availability_slots).replace!(template_dates, preserve_workout_ids: preserve_workout_ids)
      end
    end

    def initialize(plan:, slots:)
      @plan = plan
      @slots = slots.map do |slot|
        attributes = slot.respond_to?(:weekday) ? { weekday: slot.weekday, duration_minutes: slot.duration_minutes, intent: slot.intent } : slot.symbolize_keys
        Availability.new(weekday: Integer(attributes[:weekday]), duration_minutes: Integer(attributes[:duration_minutes]), intent: attributes[:intent])
      end.sort_by(&:weekday).freeze
    end

    def replace!(range, preserve_workout_ids: [])
      @plan.with_lock { replace_under_lock!(range, preserve_workout_ids: preserve_workout_ids) }
    end

    private

    def replace_under_lock!(range, preserve_workout_ids:)
      dates = range.select { |date| date >= Date.current && date.between?(@plan.starts_on, @plan.ends_on) }
      return if dates.empty?

      @generation_contexts = {}
      @pre_break_levels = pre_break_levels
      replaceable_workouts(preserve_workout_ids).where(scheduled_on: dates & blocked_dates(dates)).destroy_all
      replaceable_workouts(preserve_workout_ids).where(kind: "workout", scheduled_on: dates).destroy_all
      prescriptions.filter_map { |item| prepared_prescription(item, dates) }.each do |item|
        next if @plan.planned_workouts.where(scheduled_on: item.scheduled_on).exists?

        phase = @plan.plan_phases.find { |candidate| item.scheduled_on.between?(candidate.starts_on, candidate.ends_on) }
        workout = @plan.planned_workouts.build(
          plan_phase: phase,
          scheduled_on: item.scheduled_on,
          kind: item.kind,
          intent: item.intent,
          subtype: item.subtype,
          duration_minutes: item.duration_minutes,
          progression_level: item.progression_level,
          generation_context: @generation_contexts.fetch(item.scheduled_on, item.generation_context),
          variation_key: item.variation_key,
          name: item.name,
          purpose: item.purpose,
          detail_status: :outline)
        workout.assign_metrics(item.metrics)
        workout.save!
      end
      WorkoutBuilder.new(@plan).call
    end

    def replaceable_workouts(preserve_workout_ids)
      @plan.planned_workouts.planned.where.not(id: preserve_workout_ids)
    end

    def prescriptions
      PlanBuilder.new(
        ExistingPlanConfiguration.new(plan: @plan, availability: @slots),
        time_off_timeline: timeline).preview.prescriptions
    end

    def prepared_prescription(item, dates)
      return unless dates.include?(item.scheduled_on)
      return unless %w[workout opener].include?(item.kind)
      return if timeline.break_on(item.scheduled_on)
      return if timeline.ramp_period_for(item.scheduled_on) && item.kind != "workout"
      return item unless item.kind == "workout"

      reentry_prescription(item)
    end

    def blocked_dates(dates)
      dates.select { |date| timeline.blocked?(date) }
    end

    def reentry_prescription(item)
      period = timeline.ramp_period_for(item.scheduled_on)
      return illness_reentry(item, period) if period

      period = timeline.latest_completed_before(item.scheduled_on)
      return item unless period

      resume_after_break(item, period)
    end

    def illness_reentry(item, period)
      ramp = ReturnRamp.new(ends_on: period.ends_on, days: period.return_ramp_days)
      stage = ramp.stage_on(item.scheduled_on)
      subtype, level, variation_key = case stage
      when 0 then [ :recovery, nil, nil ]
      when 1 then [ :endurance, nil, nil ]
      when 2 then [ item.intensity? ? :tempo : :endurance, item.intensity? ? 1 : nil, nil ]
      else [ item.subtype, item.intensity? ? resumed_level(item, period) : nil, item.variation_key ]
      end
      band = ramp.target_band(item.scheduled_on, intensity: item.intensity?)
      recalculate(
        item,
        subtype: subtype,
        duration_minutes: Training::Rules.reduced_duration(item.duration_minutes, ramp.duration_factor(item.scheduled_on)),
        progression_level: level,
        variation_key: variation_key,
        load_adjustments: band ? { "return_target_band" => band } : {},
        return_ramp_stage: stage + 1,
        purpose: "Return-to-training stage #{stage + 1} after #{period.reason.humanize.downcase}.")
    end

    # Once weekly progression has caught up with the plan, the break no longer
    # holds the session back, so it keeps its normal prescription.
    def resume_after_break(item, period)
      return item unless item.intensity?

      level = resumed_level(item, period)
      return item if level >= biased_level(item)

      recalculate(
        item,
        subtype: item.subtype,
        duration_minutes: item.duration_minutes,
        progression_level: level,
        variation_key: item.variation_key,
        purpose: "Resuming progression after #{period.reason.humanize.downcase} time off.")
    end

    def resumed_level(item, period)
      baseline = @pre_break_levels.fetch(period.id).fetch(item.subtype, 1)
      ceiling = if period.return_ramp_days
        ReturnRamp.new(ends_on: period.ends_on, days: period.return_ramp_days).progression_level(item.scheduled_on, baseline: baseline)
      else
        baseline + ((item.scheduled_on - period.ends_on - 1) / 7).floor
      end
      [ biased_level(item), ceiling ].min
    end

    def biased_level(item)
      Training::Progression.level(
        baseline: item.progression_level,
        bias: @plan.intensity_bias,
        maximum: item.phase == "taper" ? item.generation_context["maximum_level"] : nil)
    end

    def recalculate(item, subtype:, duration_minutes:, progression_level:, purpose:, variation_key: nil, load_adjustments: {}, return_ramp_stage: nil)
      level = progression_level || 1
      definition = Workouts::DefinitionFactory.for(@plan).build(
        kind: "workout",
        subtype: subtype,
        duration_minutes: duration_minutes,
        progression_level: level,
        variation_key: variation_key || Workouts::Variations.default_key(subtype),
        phase: item.phase,
        load_adjustments: (item.phase == "taper" ? item.definition.load_adjustments : {}).merge(load_adjustments))
      context = item.generation_context.merge("load_adjustments" => definition.load_adjustments)
      if item.intensity?
        context.merge!("baseline_level" => item.progression_level, "maximum_level" => definition.progression_level)
      end
      context["return_ramp_stage"] = return_ramp_stage if return_ramp_stage
      @generation_contexts[item.scheduled_on] = context
      metrics = Metrics::WorkoutCalculator.new(steps: definition.steps, ftp_watts: @plan.ftp_watts_for_planning).call
      item.with(
        subtype: definition.subtype,
        duration_minutes: duration_minutes,
        progression_level: definition.progression_level,
        variation_key: definition.variation_key,
        name: definition.name,
        purpose: purpose,
        main_set_summary: definition.main_set_summary,
        metrics: metrics,
        definition: definition)
    end

    def pre_break_levels
      workouts = @plan.planned_workouts.workout.where.not(status: :missed).where.not(progression_level: nil).to_a
      time_off_periods.to_h do |period|
        [ period.id, PreBreakProgression.levels(workouts, before: period.starts_on) ]
      end
    end

    def timeline
      @timeline ||= TimeOffTimeline.new(time_off_periods)
    end

    def time_off_periods
      @time_off_periods ||= @plan.time_off_periods.order(:starts_on).to_a
    end
  end
end
