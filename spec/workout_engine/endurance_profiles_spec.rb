require "engine_helper"

RSpec.describe "Endurance profiles" do
  [ 30, 31, 45, 60, 90, 120, 180, 240 ].each do |duration|
    it "fits five distinct endurance profiles into #{duration} minutes with comparable load" do
      workouts = %w[sustained alternating undulating progressive stepped_pyramid].map do |key|
        Workouts::Generator.new(subtype: :endurance, duration_minutes: duration, variation_key: key).call
      end
      main_sets = workouts.map { |workout| workout.steps.select { |step| step.group_key == "main" } }
      expect(main_sets[0].size).to eq(1)
      expect(main_sets[1].map(&:kind).uniq).to eq([ "steady" ])
      expect(main_sets[1].map(&:target_low_pct_ftp).uniq.size).to eq(2)
      expect(main_sets[2].map(&:kind).uniq).to eq([ "ramp" ])
      main_sets[2].each_cons(2) do |first, second|
        expect(first.end_target_low_pct_ftp).to eq(second.target_low_pct_ftp)
        expect(first.end_target_high_pct_ftp).to eq(second.target_high_pct_ftp)
      end
      expect(main_sets[3].size).to eq(1)
      expect(main_sets[3].sole.kind).to eq("ramp")
      expect(main_sets[4].size).to eq(5)
      expect(main_sets[4].map(&:kind).uniq).to eq([ "steady" ])
      expect(main_sets[4].map(&:duration_seconds)).to eq(main_sets[4].map(&:duration_seconds).reverse)
      workouts.each do |workout|
        expect(workout.name).to eq("Endurance #{duration} min")
        expect(workout.steps.sum(&:duration_seconds)).to eq(duration * 60)
        expect(workout.steps).to all(satisfy { |step| step.duration_seconds >= 30 && step.duration_seconds % 30 == 0 })
      end
      main_sets.flatten.each do |step|
        targets = [ step.target_low_pct_ftp, step.target_high_pct_ftp, step.end_target_low_pct_ftp, step.end_target_high_pct_ftp ].compact
        expect(targets).to all(be_between(60, 75))
      end
      metrics = workouts.map { |workout| Metrics::WorkoutCalculator.new(steps: workout.steps, ftp_watts: 260).call }
      metrics.permutation(2).each do |before, after|
        expect((after.estimated_tss / before.estimated_tss - 1).abs).to be <= 0.05
      end
    end
  end

  describe "progressive profile" do
    it "builds a single continuous ramp from 64–68% to 70–74% FTP in AerobicSetBuilder" do
      result = Workouts::AerobicSetBuilder.new(
        subtype: :endurance,
        duration_seconds: 2820,
        variation_key: "progressive").call

      expect(result).to be_a(Workouts::AerobicSetBuilder::Definition)
      expect(result.summary).to eq("Progressive endurance from 64–68% to 70–74% FTP")
      expect(result.steps.size).to eq(1)
      expect(result.steps.sole).to have_attributes(
        kind: "ramp",
        label: "Progressive endurance",
        duration_seconds: 2820,
        target_low_pct_ftp: 64.0,
        target_high_pct_ftp: 68.0,
        end_target_low_pct_ftp: 70.0,
        end_target_high_pct_ftp: 74.0,
        group_key: "main")
    end

    [ 30, 45, 60, 90, 120, 180 ].each do |duration|
      it "WKO-002 / WKO-009 generates a calibrated #{duration}-minute progressive endurance workout" do
        sustained = Workouts::Generator.new(
          subtype: :endurance,
          duration_minutes: duration,
          variation_key: "sustained").call
        progressive = Workouts::Generator.new(
          subtype: :endurance,
          duration_minutes: duration,
          variation_key: "progressive").call

        expect(progressive.name).to eq("Endurance #{duration} min")
        expect(progressive.main_set_summary).to eq("Progressive endurance from 64–68% to 70–74% FTP")
        expect(progressive.progression_level).to be_nil
        expect(progressive.steps.sum(&:duration_seconds)).to eq(duration * 60)
        expect(progressive.steps).to all(satisfy { |step| step.duration_seconds >= 30 && step.duration_seconds % 30 == 0 })

        main = progressive.steps.select { |step| step.group_key == "main" }
        expect(main.size).to eq(1)
        expect(main.sole).to have_attributes(
          kind: "ramp",
          target_low_pct_ftp: 64.0,
          target_high_pct_ftp: 68.0,
          end_target_low_pct_ftp: 70.0,
          end_target_high_pct_ftp: 74.0)

        sustained_metrics = Metrics::WorkoutCalculator.new(steps: sustained.steps, ftp_watts: 260).call
        progressive_metrics = Metrics::WorkoutCalculator.new(steps: progressive.steps, ftp_watts: 260).call
        tss_delta = progressive_metrics.estimated_tss / sustained_metrics.estimated_tss - 1
        expect(tss_delta).to be_between(0, 0.016)
        expect((progressive_metrics.estimated_if - sustained_metrics.estimated_if).abs).to be <= 0.03
      end
    end

    it "respects lower_targets, return_target_band and easy_filler load adjustments" do
      baseline = Workouts::Generator.new(
        subtype: :endurance,
        duration_minutes: 60,
        variation_key: "progressive").call

      lowered = Workouts::Generator.new(
        subtype: :endurance,
        duration_minutes: 60,
        variation_key: "progressive",
        load_adjustments: { "lower_targets" => true }).call
      lowered_main = lowered.steps.select { |step| step.group_key == "main" }.sole
      expect(lowered_main).to have_attributes(
        kind: "ramp",
        target_low_pct_ftp: 64.0,
        target_high_pct_ftp: 64.0,
        end_target_low_pct_ftp: 70.0,
        end_target_high_pct_ftp: 70.0)

      bounded = Workouts::Generator.new(
        subtype: :endurance,
        duration_minutes: 60,
        variation_key: "progressive",
        load_adjustments: { "return_target_band" => [ 55, 68 ] }).call
      bounded_main = bounded.steps.select { |step| step.group_key == "main" }.sole
      expect(bounded_main).to have_attributes(
        kind: "ramp",
        target_low_pct_ftp: 64.0,
        target_high_pct_ftp: 68.0,
        end_target_low_pct_ftp: 68.0,
        end_target_high_pct_ftp: 68.0)
      expect(bounded.main_set_summary).to include("55–68% FTP")

      filled = Workouts::Generator.new(
        subtype: :endurance,
        duration_minutes: 60,
        variation_key: "progressive",
        load_adjustments: { "easy_filler" => true }).call
      expect(filled.steps).to eq(baseline.steps)
      expect(filled.steps.sum(&:duration_seconds)).to eq(60 * 60)
      expect(filled.main_set_summary).to eq(baseline.main_set_summary)
      expect(filled.load_adjustments).to eq("easy_filler" => true)
    end
  end

  describe "stepped_pyramid profile" do
    {
      1500 => [ 300, 300, 300, 300, 300 ],
      1530 => [ 300, 300, 330, 300, 300 ],
      1560 => [ 300, 330, 300, 330, 300 ],
      1590 => [ 300, 330, 330, 330, 300 ],
      1620 => [ 330, 330, 300, 330, 330 ]
    }.each do |duration_seconds, expected_durations|
      it "distributes #{duration_seconds}s symmetrically across five steady steps" do
        result = Workouts::AerobicSetBuilder.new(
          subtype: :endurance,
          duration_seconds: duration_seconds,
          variation_key: "stepped_pyramid").call
        steps = result.steps

        expect(result).to be_a(Workouts::AerobicSetBuilder::Definition)
        expect(result.summary).to eq("Stepped endurance pyramid through 64–74% FTP")
        expect(steps.map(&:duration_seconds)).to eq(expected_durations)
        expect(steps.map(&:kind)).to eq(%w[steady steady steady steady steady])
        expect(steps.map(&:group_key)).to eq(%w[main main main main main])
        expect(steps.map(&:label)).to eq(
          [
            "Low endurance",
            "Mid endurance",
            "Upper endurance",
            "Mid endurance",
            "Low endurance"
          ])
        expect(steps.map { |step| [ step.target_low_pct_ftp, step.target_high_pct_ftp ] }).to eq(
          [
            [ 64.0, 68.0 ],
            [ 67.0, 71.0 ],
            [ 70.0, 74.0 ],
            [ 67.0, 71.0 ],
            [ 64.0, 68.0 ]
          ])
      end
    end

    [ 30, 45, 60, 90, 120, 180 ].each do |duration|
      it "WKO-002 / WKO-009 generates a calibrated #{duration}-minute stepped_pyramid endurance workout" do
        sustained = Workouts::Generator.new(
          subtype: :endurance,
          duration_minutes: duration,
          variation_key: "sustained").call
        pyramid = Workouts::Generator.new(
          subtype: :endurance,
          duration_minutes: duration,
          variation_key: "stepped_pyramid").call

        expect(pyramid.name).to eq("Endurance #{duration} min")
        expect(pyramid.main_set_summary).to eq("Stepped endurance pyramid through 64–74% FTP")
        expect(pyramid.progression_level).to be_nil
        expect(pyramid.steps.sum(&:duration_seconds)).to eq(duration * 60)
        expect(pyramid.steps).to all(satisfy { |step| step.duration_seconds >= 30 && step.duration_seconds % 30 == 0 })

        main = pyramid.steps.select { |step| step.group_key == "main" }
        expect(main.size).to eq(5)
        expect(main.map(&:duration_seconds)).to eq(main.map(&:duration_seconds).reverse)

        sustained_metrics = Metrics::WorkoutCalculator.new(steps: sustained.steps, ftp_watts: 260).call
        pyramid_metrics = Metrics::WorkoutCalculator.new(steps: pyramid.steps, ftp_watts: 260).call
        expect((pyramid_metrics.estimated_tss / sustained_metrics.estimated_tss - 1).abs).to be <= 0.003
        expect((pyramid_metrics.estimated_if - sustained_metrics.estimated_if).abs).to be <= 0.03
      end
    end

    it "respects lower_targets, return_target_band and easy_filler load adjustments" do
      baseline = Workouts::Generator.new(
        subtype: :endurance,
        duration_minutes: 60,
        variation_key: "stepped_pyramid").call

      lowered = Workouts::Generator.new(
        subtype: :endurance,
        duration_minutes: 60,
        variation_key: "stepped_pyramid",
        load_adjustments: { "lower_targets" => true }).call
      lowered_main = lowered.steps.select { |step| step.group_key == "main" }
      expect(lowered_main.map { |step| [ step.target_low_pct_ftp, step.target_high_pct_ftp ] }).to eq(
        [
          [ 64.0, 64.0 ],
          [ 67.0, 67.0 ],
          [ 70.0, 70.0 ],
          [ 67.0, 67.0 ],
          [ 64.0, 64.0 ]
        ])

      bounded = Workouts::Generator.new(
        subtype: :endurance,
        duration_minutes: 60,
        variation_key: "stepped_pyramid",
        load_adjustments: { "return_target_band" => [ 55, 68 ] }).call
      bounded_main = bounded.steps.select { |step| step.group_key == "main" }
      expect(bounded_main.map { |step| [ step.target_low_pct_ftp, step.target_high_pct_ftp ] }).to eq(
        [
          [ 64.0, 68.0 ],
          [ 67.0, 68.0 ],
          [ 68.0, 68.0 ],
          [ 67.0, 68.0 ],
          [ 64.0, 68.0 ]
        ])
      expect(bounded.main_set_summary).to include("55–68% FTP")

      filled = Workouts::Generator.new(
        subtype: :endurance,
        duration_minutes: 60,
        variation_key: "stepped_pyramid",
        load_adjustments: { "easy_filler" => true }).call
      expect(filled.steps).to eq(baseline.steps)
      expect(filled.steps.sum(&:duration_seconds)).to eq(60 * 60)
      expect(filled.main_set_summary).to eq(baseline.main_set_summary)
      expect(filled.load_adjustments).to eq("easy_filler" => true)
    end
  end

  it "cycles all endurance profiles for an explicit Same shuffle" do
    expect(Workouts::Variations.next_key("sustained", subtype: :endurance)).to eq("alternating")
    expect(Workouts::Variations.next_key("alternating", subtype: :endurance)).to eq("undulating")
    expect(Workouts::Variations.next_key("undulating", subtype: :endurance)).to eq("progressive")
    expect(Workouts::Variations.next_key("progressive", subtype: :endurance)).to eq("stepped_pyramid")
    expect(Workouts::Variations.next_key("stepped_pyramid", subtype: :endurance)).to eq("sustained")
  end
end
