require "engine_helper"

RSpec.describe "Deterministic workout variations" do
  %i[recovery endurance tempo sweet_spot threshold vo2_max over_under].each do |subtype|
    keys = Workouts::Variations.keys_for(subtype)
    next if keys.length < 2

    (1..7).to_a.product([ 30, 45, 60, 75, 90, 120 ]).each do |level, duration|
      it "WKO-004 preserves intent and load for #{subtype} level #{level}, #{duration} min" do
        variants = keys.map do |key|
          Workouts::Generator.new(subtype: subtype, progression_level: level, duration_minutes: duration, variation_key: key).call
        end
        structures = variants.map { |workout| workout.steps.map { |step| step.to_h.except(:label, :group_key, :group_iteration) } }
        expect(structures.uniq.size).to eq(variants.size)
        expect(variants.map(&:progression_level).uniq.size).to eq(1)
        metrics = variants.map { |workout| Metrics::WorkoutCalculator.new(steps: workout.steps, ftp_watts: 260).call }
        baseline = metrics.first
        metrics.drop(1).each do |variant|
          expect((variant.estimated_if - baseline.estimated_if).abs).to be <= 0.03
          expect((variant.estimated_tss / baseline.estimated_tss - 1).abs).to be <= 0.05
        end
        # Both directions matter because the deterministic cycle wraps back to the first variation.
        metrics.each_cons(2).to_a.push([ metrics.last, metrics.first ]).each do |before, after|
          expect((after.estimated_if - before.estimated_if).abs).to be <= 0.03
          expect((after.estimated_tss / before.estimated_tss - 1).abs).to be <= 0.05
        end
      end
    end
  end

  describe Workouts::Variations do
    let(:intensity_subtypes) { %i[tempo sweet_spot threshold vo2_max over_under] }

    it "declares per-subtype active intensity variation keys without redistributed_recovery" do
      expect(Training::Rules::INTENSITY_VARIATION_KEYS).to be_a(Hash)
      expect(Training::Rules::INTENSITY_VARIATION_KEYS.keys).to match_array(intensity_subtypes)
      intensity_subtypes.each do |subtype|
        keys = described_class.keys_for(subtype)
        expect(keys).to eq(described_class.keys_for(subtype.to_s))
        expect(keys).to include("standard")
        expect(keys).not_to include("redistributed_recovery")
      end
      expect(described_class.keys_for(:recovery)).to eq(%w[steady gentle_ramp])
      expect(described_class.keys_for(:endurance)).to eq(%w[sustained alternating undulating progressive stepped_pyramid])
      expect(described_class.keys_for(:opener)).to eq(%w[activation])
      expect { described_class.keys_for(nil) }.to raise_error(ArgumentError)
      expect { described_class.keys_for(:unknown) }.to raise_error(ArgumentError)
    end

    it "returns the first declared variation key as the default for each subtype" do
      expect(described_class.default_key(:recovery)).to eq("steady")
      expect(described_class.default_key(:endurance)).to eq("sustained")
      expect(described_class.default_key(:opener)).to eq("activation")
      intensity_subtypes.each do |subtype|
        expect(described_class.default_key(subtype)).to eq("standard")
        expect(described_class.default_key(subtype.to_s)).to eq("standard")
      end
    end

    it "rotates active variation keys deterministically without randomness" do
      expect(described_class.next_key("steady", subtype: :recovery)).to eq("gentle_ramp")
      expect(described_class.next_key("gentle_ramp", subtype: :recovery)).to eq("steady")
      expect(described_class.next_key("sustained", subtype: :endurance)).to eq("alternating")
      expect(described_class.next_key("alternating", subtype: :endurance)).to eq("undulating")
      expect(described_class.next_key("undulating", subtype: :endurance)).to eq("progressive")
      expect(described_class.next_key("progressive", subtype: :endurance)).to eq("stepped_pyramid")
      expect(described_class.next_key("stepped_pyramid", subtype: :endurance)).to eq("sustained")
      expect(described_class.next_key("activation", subtype: :opener)).to eq("activation")
      intensity_subtypes.each do |subtype|
        keys = described_class.keys_for(subtype)
        keys.each_with_index do |key, index|
          expect(described_class.next_key(key, subtype: subtype)).to eq(keys[(index + 1) % keys.length])
        end
      end
      expect { described_class.next_key("unknown", subtype: :threshold) }.to raise_error(ArgumentError)
    end

    it "steps legacy redistributed_recovery cleanly to the first non-standard archetype or standard" do
      intensity_subtypes.each do |subtype|
        expect(described_class.next_key("redistributed_recovery", subtype: subtype)).to eq("standard")
        expect(described_class.next_key("redistributed_recovery", subtype: subtype.to_s)).to eq("standard")
      end

      stub_const(
        "Training::Rules::INTENSITY_VARIATION_KEYS",
        Training::Rules::INTENSITY_VARIATION_KEYS.merge(threshold: %w[standard broken progressive pyramid]))
      expect(described_class.next_key("redistributed_recovery", subtype: :threshold)).to eq("broken")
      expect(described_class.next_key("standard", subtype: :threshold)).to eq("broken")
      expect(described_class.next_key("pyramid", subtype: :threshold)).to eq("standard")

      %i[recovery endurance opener].each do |subtype|
        expect { described_class.next_key("redistributed_recovery", subtype: subtype) }.to raise_error(ArgumentError)
      end
    end

    it "accepts string and symbol subtypes and preserves selected non-endurance variations" do
      [ "recovery", :recovery ].each do |subtype|
        expect(described_class.for_generation(subtype)).to eq("steady")
        expect(described_class.for_generation(subtype, current_key: "gentle_ramp")).to eq("gentle_ramp")
      end
      intensity_subtypes.each do |subtype|
        expect(described_class.for_generation(subtype)).to eq("standard")
        expect(described_class.for_generation(subtype, current_key: "redistributed_recovery")).to eq("redistributed_recovery")
      end
      expect(described_class.for_generation(:opener)).to eq("activation")
      [ "endurance", :endurance ].each do |subtype|
        expect(described_class.for_generation(subtype)).to be_in(%w[sustained alternating undulating progressive stepped_pyramid])
      end
    end

    it "keeps legacy redistributed_recovery safely reconstructable in MainSetBuilder and Generator" do
      intensity_subtypes.each do |subtype|
        standard_main = Workouts::MainSetBuilder.new(subtype: subtype, progression_level: 3, variation_key: "standard").call
        legacy_main = Workouts::MainSetBuilder.new(subtype: subtype, progression_level: 3, variation_key: "redistributed_recovery").call
        expect(legacy_main.steps.sum(&:duration_seconds)).to eq(standard_main.steps.sum(&:duration_seconds))
        expect(legacy_main.steps.last).to have_attributes(label: "Easy after main set", duration_seconds: 30)

        shortened_main = Workouts::MainSetBuilder.new(subtype: subtype, progression_level: 1, variation_key: "redistributed_recovery", shortened: true).call
        expect(shortened_main.steps.last).to have_attributes(label: "Easy after main set", duration_seconds: 30)

        workout = Workouts::Generator.new(subtype: subtype, duration_minutes: 60, progression_level: 3, variation_key: "redistributed_recovery").call
        expect(workout.variation_key).to eq("redistributed_recovery")
        expect(workout.steps.sum(&:duration_seconds)).to eq(3600)
        expect(workout.steps.map(&:duration_seconds)).to all(be >= 30)
        expect(workout.steps.map(&:target_high_pct_ftp)).to all(be <= 120)
      end

      %i[recovery endurance].each do |subtype|
        expect do
          Workouts::Generator.new(subtype: subtype, duration_minutes: 60, variation_key: "redistributed_recovery").call
        end.to raise_error(ArgumentError, /variation key/)
      end
    end
  end
end
