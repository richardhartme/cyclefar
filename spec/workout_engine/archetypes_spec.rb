require "engine_helper"

RSpec.describe "Structural intensity archetypes (v1.1)" do
  let(:durations) { [ 30, 45, 60, 75, 90, 120 ] }
  let(:levels) { (1..7).to_a }

  SerializableStep = Data.define(
    :label,
    :duration_seconds,
    :kind,
    :target_low_pct_ftp,
    :target_high_pct_ftp,
    :end_target_low_pct_ftp,
    :end_target_high_pct_ftp) do
    def ramp? = kind == "ramp"
  end

  SerializableWorkout = Data.define(
    :scheduled_on,
    :name,
    :duration_minutes,
    :estimated_tss,
    :estimated_if,
    :estimated_work_kj,
    :workout_steps)

  def generate(subtype:, variation:, level:, duration: 120, load_adjustments: {})
    Workouts::Generator.new(
      subtype: subtype,
      duration_minutes: duration,
      progression_level: level,
      variation_key: variation,
      load_adjustments: load_adjustments).call
  end

  def metrics_for(workout, ftp_watts: 260)
    Metrics::WorkoutCalculator.new(steps: workout.steps, ftp_watts: ftp_watts).call
  end

  def serialize(workout, ftp_watts: 260)
    metrics = metrics_for(workout, ftp_watts: ftp_watts)
    serializable = SerializableWorkout.new(
      scheduled_on: Date.new(2026, 6, 1),
      name: workout.name,
      duration_minutes: workout.duration_minutes,
      estimated_tss: metrics.estimated_tss,
      estimated_if: metrics.estimated_if,
      estimated_work_kj: metrics.estimated_work_kj,
      workout_steps: workout.steps.map do |step|
        SerializableStep.new(
          label: step.label,
          duration_seconds: step.duration_seconds,
          kind: step.kind,
          target_low_pct_ftp: step.target_low_pct_ftp,
          target_high_pct_ftp: step.target_high_pct_ftp,
          end_target_low_pct_ftp: step.end_target_low_pct_ftp,
          end_target_high_pct_ftp: step.end_target_high_pct_ftp)
      end)
    IntervalsIcu::WorkoutSerializer.new(workout: serializable, ftp_watts: ftp_watts)
      .payload(external_id: "cyclefar-archetype-test")
  end

  def assert_archetype_invariants(subtype:, variation:)
    levels.product(durations).each do |level, duration|
      standard = generate(subtype: subtype, variation: "standard", level: level, duration: duration)
      workout = generate(subtype: subtype, variation: variation, level: level, duration: duration)

      expect(workout.steps.sum(&:duration_seconds)).to eq(duration * 60)
      expect(workout.progression_level).to eq(standard.progression_level)
      expect(workout.steps.map(&:duration_seconds)).to all(be >= 30)
      expect(workout.steps.map { |step| step.duration_seconds % 30 }).to all(eq(0))
      expect(workout.steps.map(&:target_high_pct_ftp)).to all(be <= 120)
      expect(workout.steps.filter_map(&:end_target_high_pct_ftp)).to all(be <= 120)

      standard_metrics = metrics_for(standard)
      metrics = metrics_for(workout)
      expect((metrics.estimated_tss / standard_metrics.estimated_tss - 1).abs).to be <= 0.05
      expect((metrics.estimated_if - standard_metrics.estimated_if).abs).to be <= 0.03
    end
  end

  def assert_load_adjustments_and_serialization(subtype:, variation:)
    levels.product(durations).each do |level, duration|
      expected_seconds = duration * 60

      base = generate(subtype: subtype, variation: variation, level: level, duration: duration)
      payload = serialize(base)
      expect(payload[:name]).to eq(base.name)
      expect(payload[:moving_time]).to eq(expected_seconds)
      expect(payload[:description].lines.count).to eq(base.steps.count)

      lowered = generate(subtype: subtype, variation: variation, level: level, duration: duration, load_adjustments: { "lower_targets" => true })
      lowered_main = lowered.steps.select { |step| step.group_key == "main" }
      expect(lowered_main.all? { |step| step.target_high_pct_ftp == step.target_low_pct_ftp }).to be(true)
      expect(lowered_main.select { |step| step.kind == "ramp" }.all? { |step| step.end_target_high_pct_ftp == step.end_target_low_pct_ftp }).to be(true)
      expect(lowered.steps.sum(&:duration_seconds)).to eq(expected_seconds)
      expect(serialize(lowered)[:description].lines.count).to eq(lowered.steps.count)

      tapered = generate(subtype: subtype, variation: variation, level: level, duration: duration, load_adjustments: { "main_set_factor" => 0.6 })
      expect(tapered.name).to eq("#{Training::Rules::SUBTYPE_NAMES.fetch(subtype)} tapered intervals")
      expect(tapered.steps.sum(&:duration_seconds)).to eq(expected_seconds)
      expect(tapered.steps.map(&:duration_seconds)).to all(be >= 30)
      expect(tapered.steps.map { |step| step.duration_seconds % 30 }).to all(eq(0))
      expect(tapered.steps.map(&:target_high_pct_ftp)).to all(be <= 120)
      expect(tapered.steps.filter_map(&:end_target_high_pct_ftp)).to all(be <= 120)
      expect(serialize(tapered)[:description].lines.count).to eq(tapered.steps.count)

      returned = generate(subtype: subtype, variation: variation, level: level, duration: duration, load_adjustments: { "return_target_band" => [ 78, 87 ] })
      expect(returned.steps.sum(&:duration_seconds)).to eq(expected_seconds)
      returned.steps.each do |step|
        targets = [ step.target_low_pct_ftp, step.target_high_pct_ftp, step.end_target_low_pct_ftp, step.end_target_high_pct_ftp ].compact
        expect(targets).to all(be <= 87)
        expect(targets).to all(be >= 78) if step.group_key == "main"
      end
      expect(serialize(returned)[:description].lines.count).to eq(returned.steps.count)

      filler = generate(subtype: subtype, variation: variation, level: level, duration: duration, load_adjustments: { "easy_filler" => true })
      expect(filler.steps.sum(&:duration_seconds)).to eq(expected_seconds)
      expect(filler.reason_codes).to include("short_main_set")
      expect(filler.steps.select { |step| step.group_key == "filler" }).not_to be_empty if duration >= 45
      expect(serialize(filler)[:description].lines.count).to eq(filler.steps.count)
    end
  end

  describe "Tempo archetypes" do
    it "declares standard, surges, broken, pyramid in order" do
      expect(Workouts::Variations.keys_for(:tempo)).to eq(%w[standard surges broken pyramid])
    end

    describe "surges" do
      it "builds 4-min cycles on divisible-by-4 blocks and 5-min cycles otherwise, with WKO-002 name and summary" do
        l3 = generate(subtype: :tempo, variation: "surges", level: 3, duration: 90)
        expect(l3.name).to eq("Tempo Surges 3x12")
        expect(l3.main_set_summary).to eq("3 x 12 min tempo with 30 sec surges every 4 min, 4 min recovery between blocks")
        main = l3.steps.select { |step| step.group_key == "main" }
        expect(main.group_by(&:group_iteration).keys).to eq([ 1, 2, 3 ])
        first_block = main.select { |step| step.group_iteration == 1 }
        expect(first_block.map { |step| [ step.label, step.duration_seconds, step.target_low_pct_ftp, step.target_high_pct_ftp ] }).to eq(
          [
            [ "Tempo base", 210, 76.0, 84.0 ],
            [ "Tempo surge", 30, 94.0, 100.0 ]
          ] * 3)

        l1 = generate(subtype: :tempo, variation: "surges", level: 1, duration: 90)
        expect(l1.name).to eq("Tempo Surges 2x10")
        expect(l1.main_set_summary).to eq("2 x 10 min tempo with 30 sec surges every 5 min, 4 min recovery between blocks")
        l1_first = l1.steps.select { |step| step.group_key == "main" && step.group_iteration == 1 }
        expect(l1_first.map { |step| [ step.label, step.duration_seconds ] }).to eq(
          [ [ "Tempo base", 270 ], [ "Tempo surge", 30 ] ] * 2)

        short = generate(subtype: :tempo, variation: "surges", level: 1, duration: 30)
        expect(short.name).to eq("Tempo Surges 2x8")
        expect(short.reason_codes).to include("short_main_set")
        expect(short.main_set_summary).to eq("2 x 8 min tempo with 30 sec surges every 4 min, 4 min recovery between blocks")
      end

      it "meets all duration, safety, calibration, load_adjustment and serialization invariants" do
        assert_archetype_invariants(subtype: :tempo, variation: "surges")
        assert_load_adjustments_and_serialization(subtype: :tempo, variation: "surges")
      end
    end

    describe "broken" do
      it "splits each block into two halves with a 60s float and exact inter-set recovery" do
        l5 = generate(subtype: :tempo, variation: "broken", level: 5, duration: 90)
        expect(l5.name).to eq("Tempo Broken 3x(2x7.5)")
        expect(l5.main_set_summary).to eq("3 x (2 x 7.5 min with 60 sec easy float), 2.5 min recovery between sets")
        main = l5.steps.select { |step| step.group_key == "main" }
        expect(main.map { |step| [ step.label, step.duration_seconds, step.target_low_pct_ftp, step.target_high_pct_ftp, step.group_iteration ] }).to eq(
          [
            [ "Tempo", 450, 78.0, 87.0, 1 ],
            [ "Tempo", 450, 78.0, 87.0, 1 ],
            [ "Tempo", 450, 78.0, 87.0, 2 ],
            [ "Tempo", 450, 78.0, 87.0, 2 ],
            [ "Tempo", 450, 78.0, 87.0, 3 ],
            [ "Tempo", 450, 78.0, 87.0, 3 ]
          ])
        recoveries = l5.steps.select { |step| step.group_key == "recovery" }
        expect(recoveries.map { |step| [ step.label, step.duration_seconds ] }).to eq(
          [
            [ "Brief recovery float", 60 ],
            [ "Recovery between efforts", 150 ],
            [ "Brief recovery float", 60 ],
            [ "Recovery between efforts", 150 ],
            [ "Brief recovery float", 60 ]
          ])

        short = generate(subtype: :tempo, variation: "broken", level: 1, duration: 30)
        expect(short.name).to eq("Tempo Broken 2x(2x4)")
        expect(short.main_set_summary).to eq("2 x (2 x 4 min with 60 sec easy float), 2 min recovery between sets")
      end

      it "meets all duration, safety, calibration, load_adjustment and serialization invariants" do
        assert_archetype_invariants(subtype: :tempo, variation: "broken")
        assert_load_adjustments_and_serialization(subtype: :tempo, variation: "broken")
      end
    end

    describe "pyramid" do
      it "matches the exact 3-block duration pyramid table from TRAINING_ENGINE.md section 14.1" do
        expected = {
          1 => [ [ 6, 8, 6 ], 120, "Tempo Pyramid 6-8-6", "6-8-6 min pyramid, 2 min recovery between blocks" ],
          2 => [ [ 8, 14, 8 ], 120, "Tempo Pyramid 8-14-8", "8-14-8 min pyramid, 2 min recovery between blocks" ],
          3 => [ [ 9, 18, 9 ], 240, "Tempo Pyramid 9-18-9", "9-18-9 min pyramid, 4 min recovery between blocks" ],
          4 => [ [ 10, 20, 10 ], 150, "Tempo Pyramid 10-20-10", "10-20-10 min pyramid, 2.5 min recovery between blocks" ],
          5 => [ [ 12, 21, 12 ], 240, "Tempo Pyramid 12-21-12", "12-21-12 min pyramid, 4 min recovery between blocks" ],
          6 => [ [ 12, 26, 12 ], 150, "Tempo Pyramid 12-26-12", "12-26-12 min pyramid, 2.5 min recovery between blocks" ],
          7 => [ [ 15, 30, 15 ], 300, "Tempo Pyramid 15-30-15", "15-30-15 min pyramid, 5 min recovery between blocks" ]
        }
        expected.each do |level, (blocks, rec_s, name, summary)|
          workout = generate(subtype: :tempo, variation: "pyramid", level: level, duration: 120)
          expect(workout.name).to eq(name)
          expect(workout.main_set_summary).to eq(summary)
          main = workout.steps.select { |step| step.group_key == "main" }
          expect(main.map(&:duration_seconds)).to eq(blocks.map { |m| m * 60 })
          expect(main.map(&:group_iteration)).to eq([ 1, 2, 3 ])
          expect(main.map { |s| [ s.target_low_pct_ftp, s.target_high_pct_ftp ] }.uniq).to eq([ [ 78.0, 87.0 ] ])
          recoveries = workout.steps.select { |step| step.group_key == "recovery" }
          expect(recoveries.map(&:duration_seconds)).to eq([ rec_s, rec_s ])
        end

        short = generate(subtype: :tempo, variation: "pyramid", level: 1, duration: 30)
        expect(short.name).to eq("Tempo Pyramid 5-6-5")
        expect(short.main_set_summary).to eq("5-6-5 min pyramid, 2 min recovery between blocks")
        expect(short.steps.select { |step| step.group_key == "main" }.map(&:duration_seconds)).to eq([ 300, 360, 300 ])
      end

      it "meets all duration, safety, calibration, load_adjustment and serialization invariants" do
        assert_archetype_invariants(subtype: :tempo, variation: "pyramid")
        assert_load_adjustments_and_serialization(subtype: :tempo, variation: "pyramid")
      end
    end
  end

  describe "Sweet Spot archetypes" do
    it "declares standard, bursts, progressive, broken in order" do
      expect(Workouts::Variations.keys_for(:sweet_spot)).to eq(%w[standard bursts progressive broken])
    end

    describe "bursts" do
      it "builds 4-min cycles on divisible-by-4 blocks and 5-min cycles otherwise, with WKO-002 name and summary" do
        l3 = generate(subtype: :sweet_spot, variation: "bursts", level: 3, duration: 90)
        expect(l3.name).to eq("Sweet Spot Bursts 3x12")
        expect(l3.main_set_summary).to eq("3 x 12 min sweet spot with 30 sec threshold bursts every 4 min, 4 min recovery between blocks")
        first_block = l3.steps.select { |step| step.group_key == "main" && step.group_iteration == 1 }
        expect(first_block.map { |step| [ step.label, step.duration_seconds, step.target_low_pct_ftp, step.target_high_pct_ftp ] }).to eq(
          [
            [ "Sweet Spot base", 210, 86.0, 92.0 ],
            [ "Threshold burst", 30, 99.0, 105.0 ]
          ] * 3)

        l5 = generate(subtype: :sweet_spot, variation: "bursts", level: 5, duration: 90)
        expect(l5.name).to eq("Sweet Spot Bursts 3x15")
        expect(l5.main_set_summary).to eq("3 x 15 min sweet spot with 30 sec threshold bursts every 5 min, 5 min recovery between blocks")
        l5_first = l5.steps.select { |step| step.group_key == "main" && step.group_iteration == 1 }
        expect(l5_first.map { |step| [ step.label, step.duration_seconds ] }).to eq(
          [ [ "Sweet Spot base", 270 ], [ "Threshold burst", 30 ] ] * 3)

        short = generate(subtype: :sweet_spot, variation: "bursts", level: 1, duration: 30)
        expect(short.name).to eq("Sweet Spot Bursts 2x8")
        expect(short.reason_codes).to include("short_main_set")
        expect(short.main_set_summary).to eq("2 x 8 min sweet spot with 30 sec threshold bursts every 4 min, 4 min recovery between blocks")
      end

      it "meets all duration, safety, calibration, load_adjustment and serialization invariants" do
        assert_archetype_invariants(subtype: :sweet_spot, variation: "bursts")
        assert_load_adjustments_and_serialization(subtype: :sweet_spot, variation: "bursts")
      end
    end

    describe "progressive" do
      it "builds progressive ramp blocks from 86-90% to 92-96% FTP and serializes ramps cleanly" do
        l4 = generate(subtype: :sweet_spot, variation: "progressive", level: 4, duration: 90)
        expect(l4.name).to eq("Sweet Spot Progressive 2x20")
        expect(l4.main_set_summary).to eq("2 x 20 min progressive ramp, 5 min recovery between blocks")
        main = l4.steps.select { |step| step.group_key == "main" }
        expect(main.map { |s| [ s.kind, s.label, s.duration_seconds, s.target_low_pct_ftp, s.target_high_pct_ftp, s.end_target_low_pct_ftp, s.end_target_high_pct_ftp, s.group_iteration ] }).to eq(
          [
            [ "ramp", "Progressive Sweet Spot", 1200, 86.0, 90.0, 92.0, 96.0, 1 ],
            [ "ramp", "Progressive Sweet Spot", 1200, 86.0, 90.0, 92.0, 96.0, 2 ]
          ])
        expect(serialize(l4)[:description]).to include("- Progressive Sweet Spot 20m ramp 88-94%")

        short = generate(subtype: :sweet_spot, variation: "progressive", level: 1, duration: 30)
        expect(short.name).to eq("Sweet Spot Progressive 2x8")
        expect(short.main_set_summary).to eq("2 x 8 min progressive ramp, 4 min recovery between blocks")
      end

      it "meets all duration, safety, calibration, load_adjustment and serialization invariants" do
        assert_archetype_invariants(subtype: :sweet_spot, variation: "progressive")
        assert_load_adjustments_and_serialization(subtype: :sweet_spot, variation: "progressive")
      end
    end

    describe "broken" do
      it "splits each Sweet Spot block into two halves with a 60s float and exact inter-set recovery" do
        l5 = generate(subtype: :sweet_spot, variation: "broken", level: 5, duration: 90)
        expect(l5.name).to eq("Sweet Spot Broken 3x(2x7.5)")
        expect(l5.main_set_summary).to eq("3 x (2 x 7.5 min with 60 sec easy float), 3.5 min recovery between sets")
        main = l5.steps.select { |step| step.group_key == "main" }
        expect(main.map(&:duration_seconds)).to eq([ 450, 450, 450, 450, 450, 450 ])
        expect(main.map { |s| [ s.target_low_pct_ftp, s.target_high_pct_ftp ] }.uniq).to eq([ [ 88.0, 94.0 ] ])
        recoveries = l5.steps.select { |step| step.group_key == "recovery" }
        expect(recoveries.map { |step| [ step.label, step.duration_seconds ] }).to eq(
          [
            [ "Brief recovery float", 60 ],
            [ "Recovery between efforts", 210 ],
            [ "Brief recovery float", 60 ],
            [ "Recovery between efforts", 210 ],
            [ "Brief recovery float", 60 ]
          ])

        short = generate(subtype: :sweet_spot, variation: "broken", level: 1, duration: 30)
        expect(short.name).to eq("Sweet Spot Broken 2x(2x4)")
        expect(short.main_set_summary).to eq("2 x (2 x 4 min with 60 sec easy float), 2 min recovery between sets")
      end

      it "meets all duration, safety, calibration, load_adjustment and serialization invariants" do
        assert_archetype_invariants(subtype: :sweet_spot, variation: "broken")
        assert_load_adjustments_and_serialization(subtype: :sweet_spot, variation: "broken")
      end
    end
  end

  describe "Threshold archetypes" do
    it "declares standard, broken, progressive, pyramid in order and leaves vo2_max and over_under at standard" do
      expect(Workouts::Variations.keys_for(:threshold)).to eq(%w[standard broken progressive pyramid])
      expect(Workouts::Variations.keys_for(:vo2_max)).to eq(%w[standard])
      expect(Workouts::Variations.keys_for(:over_under)).to eq(%w[standard])
    end

    describe "broken" do
      it "uses 90s floats on L1, L3, L6 and 60s floats on short, L2, L4, L5, L7 with level-appropriate targets" do
        expected = {
          1 => [ 90, 120, [ 95.0, 102.0 ], "Threshold Broken 4x(2x3)", "4 x (2 x 3 min with 90 sec easy float), 2 min recovery between sets" ],
          2 => [ 60, 150, [ 95.0, 102.0 ], "Threshold Broken 3x(2x4)", "3 x (2 x 4 min with 60 sec easy float), 2.5 min recovery between sets" ],
          3 => [ 90, 120, [ 95.0, 102.0 ], "Threshold Broken 4x(2x4)", "4 x (2 x 4 min with 90 sec easy float), 2 min recovery between sets" ],
          4 => [ 60, 210, [ 95.0, 102.0 ], "Threshold Broken 3x(2x5)", "3 x (2 x 5 min with 60 sec easy float), 3.5 min recovery between sets" ],
          5 => [ 60, 210, [ 95.0, 100.0 ], "Threshold Broken 3x(2x6)", "3 x (2 x 6 min with 60 sec easy float), 3.5 min recovery between sets" ],
          6 => [ 90, 180, [ 95.0, 100.0 ], "Threshold Broken 2x(2x10)", "2 x (2 x 10 min with 90 sec easy float), 3 min recovery between sets" ],
          7 => [ 60, 210, [ 95.0, 100.0 ], "Threshold Broken 3x(2x7.5)", "3 x (2 x 7.5 min with 60 sec easy float), 3.5 min recovery between sets" ]
        }
        expected.each do |level, (float_s, inter_s, target, name, summary)|
          workout = generate(subtype: :threshold, variation: "broken", level: level, duration: 120)
          expect(workout.name).to eq(name)
          expect(workout.main_set_summary).to eq(summary)
          main = workout.steps.select { |step| step.group_key == "main" }
          expect(main.map { |s| [ s.target_low_pct_ftp, s.target_high_pct_ftp ] }.uniq).to eq([ target ])
          floats = workout.steps.select { |step| step.label == "Brief recovery float" }
          inter = workout.steps.select { |step| step.label == "Recovery between efforts" }
          expect(floats.map(&:duration_seconds).uniq).to eq([ float_s ])
          expect(inter.map(&:duration_seconds).uniq).to eq([ inter_s ])
        end

        short = generate(subtype: :threshold, variation: "broken", level: 1, duration: 30)
        expect(short.name).to eq("Threshold Broken 2x(2x3)")
        expect(short.main_set_summary).to eq("2 x (2 x 3 min with 60 sec easy float), 2 min recovery between sets")
        expect(short.steps.select { |step| step.label == "Brief recovery float" }.map(&:duration_seconds)).to eq([ 60, 60 ])
      end

      it "meets all duration, safety, calibration, load_adjustment and serialization invariants" do
        assert_archetype_invariants(subtype: :threshold, variation: "broken")
        assert_load_adjustments_and_serialization(subtype: :threshold, variation: "broken")
      end
    end

    describe "progressive" do
      it "ramps 93-97% to 99-104% on short and L1-L4, and 93-97% to 98-102% on L5-L7" do
        l3 = generate(subtype: :threshold, variation: "progressive", level: 3, duration: 90)
        expect(l3.name).to eq("Threshold Progressive 4x8")
        expect(l3.main_set_summary).to eq("4 x 8 min progressive ramp, 4 min recovery between blocks")
        l3_main = l3.steps.select { |step| step.group_key == "main" }
        expect(l3_main.map { |s| [ s.kind, s.label, s.target_low_pct_ftp, s.target_high_pct_ftp, s.end_target_low_pct_ftp, s.end_target_high_pct_ftp ] }.uniq).to eq(
          [ [ "ramp", "Progressive Threshold", 93.0, 97.0, 99.0, 104.0 ] ])
        expect(serialize(l3)[:description]).to include("- Progressive Threshold 8m ramp 95-102%")

        l5 = generate(subtype: :threshold, variation: "progressive", level: 5, duration: 90)
        expect(l5.name).to eq("Threshold Progressive 3x12")
        expect(l5.main_set_summary).to eq("3 x 12 min progressive ramp, 5 min recovery between blocks")
        l5_main = l5.steps.select { |step| step.group_key == "main" }
        expect(l5_main.map { |s| [ s.target_low_pct_ftp, s.target_high_pct_ftp, s.end_target_low_pct_ftp, s.end_target_high_pct_ftp ] }.uniq).to eq(
          [ [ 93.0, 97.0, 98.0, 102.0 ] ])
        expect(serialize(l5)[:description]).to include("- Progressive Threshold 12m ramp 95-100%")

        short = generate(subtype: :threshold, variation: "progressive", level: 1, duration: 30)
        expect(short.name).to eq("Threshold Progressive 2x6")
        expect(short.main_set_summary).to eq("2 x 6 min progressive ramp, 4 min recovery between blocks")
        short_main = short.steps.select { |step| step.group_key == "main" }
        expect(short_main.map { |s| [ s.end_target_low_pct_ftp, s.end_target_high_pct_ftp ] }.uniq).to eq([ [ 99.0, 104.0 ] ])
      end

      it "meets all duration, safety, calibration, load_adjustment and serialization invariants" do
        assert_archetype_invariants(subtype: :threshold, variation: "progressive")
        assert_load_adjustments_and_serialization(subtype: :threshold, variation: "progressive")
      end
    end

    describe "pyramid" do
      it "matches the exact duration pyramid table and level-appropriate target bands from section 14.1" do
        expected = {
          1 => [ [ 4, 8, 8, 4 ], 240, [ 95.0, 102.0 ], "Threshold Pyramid 4-8-8-4", "4-8-8-4 min pyramid, 4 min recovery between blocks" ],
          2 => [ [ 6, 12, 6 ], 240, [ 95.0, 102.0 ], "Threshold Pyramid 6-12-6", "6-12-6 min pyramid, 4 min recovery between blocks" ],
          3 => [ [ 6, 10, 10, 6 ], 240, [ 95.0, 102.0 ], "Threshold Pyramid 6-10-10-6", "6-10-10-6 min pyramid, 4 min recovery between blocks" ],
          4 => [ [ 8, 14, 8 ], 300, [ 95.0, 102.0 ], "Threshold Pyramid 8-14-8", "8-14-8 min pyramid, 5 min recovery between blocks" ],
          5 => [ [ 9, 18, 9 ], 300, [ 95.0, 100.0 ], "Threshold Pyramid 9-18-9", "9-18-9 min pyramid, 5 min recovery between blocks" ],
          6 => [ [ 10, 20, 10 ], 180, [ 95.0, 100.0 ], "Threshold Pyramid 10-20-10", "10-20-10 min pyramid, 3 min recovery between blocks" ],
          7 => [ [ 12, 21, 12 ], 300, [ 95.0, 100.0 ], "Threshold Pyramid 12-21-12", "12-21-12 min pyramid, 5 min recovery between blocks" ]
        }
        expected.each do |level, (blocks, rec_s, target, name, summary)|
          workout = generate(subtype: :threshold, variation: "pyramid", level: level, duration: 120)
          expect(workout.name).to eq(name)
          expect(workout.main_set_summary).to eq(summary)
          main = workout.steps.select { |step| step.group_key == "main" }
          expect(main.map(&:duration_seconds)).to eq(blocks.map { |m| m * 60 })
          expect(main.map(&:group_iteration)).to eq((1..blocks.length).to_a)
          expect(main.map { |s| [ s.target_low_pct_ftp, s.target_high_pct_ftp ] }.uniq).to eq([ target ])
          recoveries = workout.steps.select { |step| step.group_key == "recovery" }
          expect(recoveries.map(&:duration_seconds)).to eq([ rec_s ] * (blocks.length - 1))
        end

        short = generate(subtype: :threshold, variation: "pyramid", level: 1, duration: 30)
        expect(short.name).to eq("Threshold Pyramid 3-6-3")
        expect(short.main_set_summary).to eq("3-6-3 min pyramid, 2 min recovery between blocks")
        expect(short.steps.select { |step| step.group_key == "main" }.map(&:duration_seconds)).to eq([ 180, 360, 180 ])
      end

      it "meets all duration, safety, calibration, load_adjustment and serialization invariants" do
        assert_archetype_invariants(subtype: :threshold, variation: "pyramid")
        assert_load_adjustments_and_serialization(subtype: :threshold, variation: "pyramid")
      end
    end
  end
end
