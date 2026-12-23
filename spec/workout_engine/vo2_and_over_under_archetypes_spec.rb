require "engine_helper"

RSpec.describe "VO2 Max and Over-Unders structural archetypes" do
  describe "VO2 Max micro_intervals" do
    it "WKO-002 builds 60/30s micro-interval sets with exact structure, name and summary" do
      workout = Workouts::Generator.new(
        subtype: :vo2_max,
        duration_minutes: 60,
        progression_level: 3,
        variation_key: "micro_intervals").call

      expect(workout.name).to eq("VO2 Max 60/30s (3x5)")
      expect(workout.main_set_summary).to eq("3 x (5 x 60 sec on / 30 sec off), 3 min recovery between sets")
      expect(workout.progression_level).to eq(3)
      expect(workout.steps.sum(&:duration_seconds)).to eq(3600)

      main = workout.steps.select { |step| step.group_key == "main" }
      expect(main.length).to eq(15)
      expect(main.map(&:label).uniq).to eq([ "VO2 60s on" ])
      expect(main.map(&:duration_seconds).uniq).to eq([ 60 ])
      expect(main.map { |step| [ step.target_low_pct_ftp, step.target_high_pct_ftp ] }.uniq).to eq([ [ 113, 119 ] ])
      expect(main.group_by(&:group_iteration).transform_values(&:size)).to eq(1 => 5, 2 => 5, 3 => 5)

      offs = workout.steps.select { |step| step.label == "VO2 30s off" }
      expect(offs.length).to eq(12)
      expect(offs).to all(
        have_attributes(
          duration_seconds: 30,
          target_low_pct_ftp: 55.0,
          target_high_pct_ftp: 63.0,
          group_key: "recovery",
          group_iteration: nil))

      set_recoveries = workout.steps.select { |step| step.label == "Recovery between efforts" }
      expect(set_recoveries.map(&:duration_seconds)).to eq([ 180, 180 ])
      expect(set_recoveries).to all(
        have_attributes(
          target_low_pct_ftp: 50.0,
          target_high_pct_ftp: 60.0,
          group_key: "recovery",
          group_iteration: nil))
    end

    it "formats half-minute inter-set recovery with one decimal and uses short form at 30 minutes" do
      level_four = Workouts::Generator.new(
        subtype: :vo2_max,
        duration_minutes: 60,
        progression_level: 4,
        variation_key: "micro_intervals").call
      expect(level_four.name).to eq("VO2 Max 60/30s (3x6)")
      expect(level_four.main_set_summary).to eq("3 x (6 x 60 sec on / 30 sec off), 3.5 min recovery between sets")

      short = Workouts::Generator.new(
        subtype: :vo2_max,
        duration_minutes: 30,
        progression_level: 7,
        variation_key: "micro_intervals").call
      expect(short.name).to eq("VO2 Max 60/30s (2x4)")
      expect(short.main_set_summary).to eq("2 x (4 x 60 sec on / 30 sec off), 6 min recovery between sets")
      expect(short.reason_codes).to include("short_main_set", "compressed_warm_up")
      expect(short.steps.sum(&:duration_seconds)).to eq(1800)
    end
  end

  describe "VO2 Max hard_start" do
    it "WKO-002 opens 3-minute intervals with a 60s hard start capped at 120% and settles below base" do
      workout = Workouts::Generator.new(
        subtype: :vo2_max,
        duration_minutes: 60,
        progression_level: 3,
        variation_key: "hard_start").call

      expect(workout.name).to eq("VO2 Max Hard-Start 5x3")
      expect(workout.main_set_summary).to eq("5 x 3 min (60 sec hard start + settle), 3 min recovery between blocks")
      expect(workout.steps.sum(&:duration_seconds)).to eq(3600)

      main = workout.steps.select { |step| step.group_key == "main" }
      blocks = main.group_by(&:group_iteration)
      expect(blocks.keys).to eq([ 1, 2, 3, 4, 5 ])
      blocks.each_value do |pair|
        expect(pair.length).to eq(2)
        expect(pair[0]).to have_attributes(label: "VO2 hard start", duration_seconds: 60, target_low_pct_ftp: 114.0, target_high_pct_ftp: 120.0)
        expect(pair[1]).to have_attributes(label: "VO2 settle", duration_seconds: 120, target_low_pct_ftp: 108.0, target_high_pct_ftp: 114.0)
      end

      recoveries = workout.steps.select { |step| step.group_key == "recovery" }
      expect(recoveries.map(&:duration_seconds)).to eq([ 180, 180, 180, 180 ])
    end

    it "uses a 30s hard start on 2-minute intervals, 60s on 5-minute intervals, and supports short 30-min fits" do
      level_one = Workouts::Generator.new(subtype: :vo2_max, duration_minutes: 60, progression_level: 1, variation_key: "hard_start").call
      expect(level_one.name).to eq("VO2 Max Hard-Start 5x2")
      expect(level_one.main_set_summary).to eq("5 x 2 min (30 sec hard start + settle), 3 min recovery between blocks")
      first_pair = level_one.steps.select { |step| step.group_key == "main" }.first(2)
      expect(first_pair[0]).to have_attributes(duration_seconds: 30, target_low_pct_ftp: 116.0, target_high_pct_ftp: 120.0)
      expect(first_pair[1]).to have_attributes(duration_seconds: 90, target_low_pct_ftp: 110.0, target_high_pct_ftp: 116.0)

      level_seven = Workouts::Generator.new(subtype: :vo2_max, duration_minutes: 90, progression_level: 7, variation_key: "hard_start").call
      expect(level_seven.name).to eq("VO2 Max Hard-Start 5x5")
      first_seven = level_seven.steps.select { |step| step.group_key == "main" }.first(2)
      expect(first_seven[0]).to have_attributes(duration_seconds: 60, target_low_pct_ftp: 110.0, target_high_pct_ftp: 116.0)
      expect(first_seven[1]).to have_attributes(duration_seconds: 240, target_low_pct_ftp: 104.0, target_high_pct_ftp: 110.0)

      short = Workouts::Generator.new(subtype: :vo2_max, duration_minutes: 30, progression_level: 7, variation_key: "hard_start").call
      expect(short.name).to eq("VO2 Max Hard-Start 4x2")
      expect(short.reason_codes).to include("short_main_set")
      expect(short.steps.sum(&:duration_seconds)).to eq(1800)
    end
  end

  describe "VO2 Max descending" do
    it "WKO-002 builds descending VO2 blocks with duration-banded targets, name and summary" do
      workout = Workouts::Generator.new(
        subtype: :vo2_max,
        duration_minutes: 60,
        progression_level: 3,
        variation_key: "descending").call

      expect(workout.name).to eq("VO2 Max Descending 4-3.5-3-2.5-2")
      expect(workout.main_set_summary).to eq("4-3.5-3-2.5-2 min descending intervals, 3 min recovery between blocks")
      expect(workout.steps.sum(&:duration_seconds)).to eq(3600)

      main = workout.steps.select { |step| step.group_key == "main" }
      expect(main.map(&:label).uniq).to eq([ "VO2 Max" ])
      expect(main.map(&:group_iteration)).to eq([ 1, 2, 3, 4, 5 ])
      expect(main.map(&:duration_seconds)).to eq([ 240, 210, 180, 150, 120 ])
      expect(main.map { |step| [ step.target_low_pct_ftp, step.target_high_pct_ftp ] }).to eq(
        [ [ 108, 114 ], [ 110, 116 ], [ 110, 116 ], [ 112, 118 ], [ 112, 118 ] ])

      recoveries = workout.steps.select { |step| step.group_key == "recovery" }
      expect(recoveries.map(&:duration_seconds)).to eq([ 180, 180, 180, 180 ])
    end

    it "covers shortest and longest VO2 target bands and uses short 30-min form" do
      level_one = Workouts::Generator.new(subtype: :vo2_max, duration_minutes: 60, progression_level: 1, variation_key: "descending").call
      expect(level_one.name).to eq("VO2 Max Descending 3-2.5-2-1.5-1")
      main_one = level_one.steps.select { |step| step.group_key == "main" }
      expect(main_one.last(2).map { |step| [ step.target_low_pct_ftp, step.target_high_pct_ftp ] }).to eq([ [ 114, 120 ], [ 114, 120 ] ])

      level_five = Workouts::Generator.new(subtype: :vo2_max, duration_minutes: 90, progression_level: 5, variation_key: "descending").call
      expect(level_five.name).to eq("VO2 Max Descending 5-4.5-4-3.5-3")
      expect(level_five.main_set_summary).to eq("5-4.5-4-3.5-3 min descending intervals, 4 min recovery between blocks")
      main_five = level_five.steps.select { |step| step.group_key == "main" }
      expect(main_five.first(2).map { |step| [ step.target_low_pct_ftp, step.target_high_pct_ftp ] }).to eq([ [ 106, 112 ], [ 108, 114 ] ])

      short = Workouts::Generator.new(subtype: :vo2_max, duration_minutes: 30, progression_level: 7, variation_key: "descending").call
      expect(short.name).to eq("VO2 Max Descending 3-2-2-1")
      expect(short.main_set_summary).to eq("3-2-2-1 min descending intervals, 3 min recovery between blocks")
      expect(short.reason_codes).to include("short_main_set")
      expect(short.steps.sum(&:duration_seconds)).to eq(1800)
    end
  end

  describe "Over-Unders tight" do
    it "WKO-002 alternates 60s Under and 60s Over on even-minute blocks with exact name and summary" do
      workout = Workouts::Generator.new(
        subtype: :over_under,
        duration_minutes: 90,
        progression_level: 4,
        variation_key: "tight").call

      expect(workout.name).to eq("Over-Unders 1:1 3x12")
      expect(workout.main_set_summary).to eq("3 x 12 min (1 min under / 1 min over), 5 min recovery between blocks")
      expect(workout.steps.sum(&:duration_seconds)).to eq(5400)

      blocks = workout.steps.select { |step| step.group_key == "main" }.group_by(&:group_iteration)
      expect(blocks.keys).to eq([ 1, 2, 3 ])
      blocks.each_value do |segments|
        expect(segments.map(&:label)).to eq([ "Under", "Over" ] * 6)
        expect(segments.map(&:duration_seconds).uniq).to eq([ 60 ])
        expect(segments.select { |step| step.label == "Under" }.map { |step| [ step.target_low_pct_ftp, step.target_high_pct_ftp ] }.uniq).to eq([ [ 85, 91 ] ])
        expect(segments.select { |step| step.label == "Over" }.map { |step| [ step.target_low_pct_ftp, step.target_high_pct_ftp ] }.uniq).to eq([ [ 99, 105 ] ])
      end

      recoveries = workout.steps.select { |step| step.group_key == "recovery" }
      expect(recoveries.map(&:duration_seconds)).to eq([ 300, 300 ])
    end

    it "starts and finishes odd-minute blocks on Under and uses short 30-min form" do
      level_one = Workouts::Generator.new(subtype: :over_under, duration_minutes: 60, progression_level: 1, variation_key: "tight").call
      expect(level_one.name).to eq("Over-Unders 1:1 2x9")
      blocks = level_one.steps.select { |step| step.group_key == "main" }.group_by(&:group_iteration)
      blocks.each_value do |segments|
        expect(segments.map(&:label)).to eq([ "Under", "Over", "Under", "Over", "Under", "Over", "Under", "Over", "Under" ])
      end

      short = Workouts::Generator.new(subtype: :over_under, duration_minutes: 30, progression_level: 7, variation_key: "tight").call
      expect(short.name).to eq("Over-Unders 1:1 2x6")
      expect(short.main_set_summary).to eq("2 x 6 min (1 min under / 1 min over), 5 min recovery between blocks")
      expect(short.reason_codes).to include("short_main_set")
      expect(short.steps.sum(&:duration_seconds)).to eq(1800)
    end
  end

  describe "Over-Unders ramped" do
    it "WKO-002 builds ramped Under-to-Over and Over-to-Under cycles with exact name and summary" do
      workout = Workouts::Generator.new(
        subtype: :over_under,
        duration_minutes: 90,
        progression_level: 4,
        variation_key: "ramped").call

      expect(workout.name).to eq("Over-Unders Ramped 3x12")
      expect(workout.main_set_summary).to eq("3 x 12 min ramped over-unders (3 min up / 1 min down), 5 min recovery between blocks")
      expect(workout.steps.sum(&:duration_seconds)).to eq(5400)

      blocks = workout.steps.select { |step| step.group_key == "main" }.group_by(&:group_iteration)
      expect(blocks.keys).to eq([ 1, 2, 3 ])
      blocks.each_value do |segments|
        expect(segments.length).to eq(6)
        segments.each_slice(2) do |up, down|
          expect(up).to have_attributes(
            kind: "ramp",
            label: "Under to Over",
            duration_seconds: 180,
            target_low_pct_ftp: 86.0,
            target_high_pct_ftp: 90.0,
            end_target_low_pct_ftp: 100.0,
            end_target_high_pct_ftp: 104.0)
          expect(down).to have_attributes(
            kind: "ramp",
            label: "Over to Under",
            duration_seconds: 60,
            target_low_pct_ftp: 102.0,
            target_high_pct_ftp: 106.0,
            end_target_low_pct_ftp: 88.0,
            end_target_high_pct_ftp: 92.0)
        end
      end

      recoveries = workout.steps.select { |step| step.group_key == "recovery" }
      expect(recoveries.map(&:duration_seconds)).to eq([ 300, 300 ])
    end

    it "uses 2:1 cycles on level 6 and short 30-minute fits" do
      level_six = Workouts::Generator.new(subtype: :over_under, duration_minutes: 90, progression_level: 6, variation_key: "ramped").call
      expect(level_six.name).to eq("Over-Unders Ramped 3x15")
      expect(level_six.main_set_summary).to eq("3 x 15 min ramped over-unders (2 min up / 1 min down), 6 min recovery between blocks")

      short = Workouts::Generator.new(subtype: :over_under, duration_minutes: 30, progression_level: 7, variation_key: "ramped").call
      expect(short.name).to eq("Over-Unders Ramped 2x6")
      expect(short.main_set_summary).to eq("2 x 6 min ramped over-unders (2 min up / 1 min down), 5 min recovery between blocks")
      expect(short.reason_codes).to include("short_main_set")
      expect(short.steps.sum(&:duration_seconds)).to eq(1800)
    end
  end

  describe "exhaustive calibration and invariants across levels 1..7 and durations 30..120" do
    archetypes = {
      vo2_max: %w[micro_intervals hard_start descending],
      over_under: %w[tight ramped]
    }
    durations = [ 30, 45, 60, 75, 90, 120 ]

    archetypes.each do |subtype, keys|
      keys.each do |variation_key|
        it "WKO-004 satisfies duration, step, target and load calibration for #{subtype} #{variation_key}" do
          (1..7).to_a.product(durations).each do |level, duration|
            standard = Workouts::Generator.new(
              subtype: subtype,
              duration_minutes: duration,
              progression_level: level,
              variation_key: "standard").call
            variant = Workouts::Generator.new(
              subtype: subtype,
              duration_minutes: duration,
              progression_level: level,
              variation_key: variation_key).call

            expect(variant.steps.sum(&:duration_seconds)).to eq(duration * 60)
            expect(variant.steps.map(&:position)).to eq((1..variant.steps.length).to_a)
            expect(variant.progression_level).to eq(standard.progression_level)
            expect(variant.steps.map { |step| step.to_h.except(:position) }).not_to eq(
              standard.steps.map { |step| step.to_h.except(:position) })

            variant.steps.each do |step|
              expect(step.duration_seconds).to be >= 30
              expect(step.duration_seconds % 30).to eq(0)
              expect(step.target_low_pct_ftp).to be > 0
              expect(step.target_high_pct_ftp).to be_between(step.target_low_pct_ftp, 120)
              if step.kind == "ramp"
                expect(step.end_target_low_pct_ftp).to be > 0
                expect(step.end_target_high_pct_ftp).to be_between(step.end_target_low_pct_ftp, 120)
              end
            end

            standard_metrics = Metrics::WorkoutCalculator.new(steps: standard.steps, ftp_watts: 260).call
            variant_metrics = Metrics::WorkoutCalculator.new(steps: variant.steps, ftp_watts: 260).call
            expect((variant_metrics.estimated_if - standard_metrics.estimated_if).abs).to be <= 0.03
            expect((variant_metrics.estimated_tss / standard_metrics.estimated_tss - 1).abs).to be <= 0.05
            expect((standard_metrics.estimated_tss / variant_metrics.estimated_tss - 1).abs).to be <= 0.05
          end
        end

        it "supports all load_adjustments cleanly for #{subtype} #{variation_key}" do
          normal = Workouts::Generator.new(
            subtype: subtype,
            duration_minutes: 90,
            progression_level: 4,
            variation_key: variation_key).call

          lowered = Workouts::Generator.new(
            subtype: subtype,
            duration_minutes: 90,
            progression_level: 4,
            variation_key: variation_key,
            load_adjustments: { "lower_targets" => true }).call
          expect(lowered.steps.sum(&:duration_seconds)).to eq(5400)
          lowered.steps.select { |step| step.group_key == "main" }.each do |step|
            expect(step.target_high_pct_ftp).to eq(step.target_low_pct_ftp)
            expect(step.end_target_high_pct_ftp).to eq(step.end_target_low_pct_ftp) if step.kind == "ramp"
          end

          [ 0.60, 0.75 ].each do |factor|
            tapered = Workouts::Generator.new(
              subtype: subtype,
              duration_minutes: 90,
              progression_level: 4,
              variation_key: variation_key,
              load_adjustments: { "main_set_factor" => factor }).call
            expect(tapered.steps.sum(&:duration_seconds)).to eq(5400)
            expect(tapered.steps.map(&:duration_seconds)).to all(be >= 30)
            expect(tapered.name).to eq("#{Training::Rules::SUBTYPE_NAMES.fetch(subtype)} tapered intervals")
            normal_work = normal.steps.select { |step| step.group_key == "main" }.sum(&:duration_seconds)
            tapered_work = tapered.steps.select { |step| step.group_key == "main" }.sum(&:duration_seconds)
            expect(tapered_work.to_f / normal_work).to be_within(0.08).of(factor)
          end

          returned = Workouts::Generator.new(
            subtype: subtype,
            duration_minutes: 60,
            progression_level: 3,
            variation_key: variation_key,
            load_adjustments: { "return_target_band" => [ 78, 87 ] }).call
          expect(returned.steps.sum(&:duration_seconds)).to eq(3600)
          returned.steps.each do |step|
            targets = [ step.target_low_pct_ftp, step.target_high_pct_ftp, step.end_target_low_pct_ftp, step.end_target_high_pct_ftp ].compact
            expect(targets).to all(be <= 87)
            expect(targets).to all(be >= 78) if step.group_key == "main"
          end

          filled = Workouts::Generator.new(
            subtype: subtype,
            duration_minutes: 90,
            progression_level: 5,
            variation_key: variation_key,
            load_adjustments: { "easy_filler" => true }).call
          expect(filled.steps.sum(&:duration_seconds)).to eq(5400)
          expect(filled.reason_codes).to include("short_main_set")
          expect(filled.steps.select { |step| step.group_key == "filler" }).not_to be_empty
        end
      end
    end
  end
end
