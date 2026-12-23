module Training
  # Training engine constants: zones, targets, progressions, and workout structures.
  module Rules
    def self.deep_freeze(value)
      case value
      when Hash then value.each { |key, item| deep_freeze(key); deep_freeze(item) }
      when Array then value.each { |item| deep_freeze(item) }
      end
      value.freeze
    end

    # Subtypes comparable with +subtype+ (§30): its broad intensity family, or itself.
    def self.comparable_family(subtype)
      COMPARABLE_FAMILIES.find { |members| members.include?(subtype.to_s) } || [ subtype.to_s ]
    end

    def self.reduced_duration(duration, factor)
      [ (duration * factor).round, MINIMUM_DURATION_MINUTES ].max
    end

    ENGINE_VERSION = "v1.1".freeze
    MINIMUM_DURATION_MINUTES = 30
    MINIMUM_STEP_SECONDS = 30
    SHORTER_LONGER_STEP_MINUTES = 15
    MATERIAL_CHANGE_TSS_RATIO = 0.15
    MATERIAL_CHANGE_IF_DELTA = 0.08
    PROGRESSION_LEVELS = (1..7).freeze
    PROGRESSION_BIAS_BOUNDS = [ -2, 2 ].freeze
    FEEDBACK_HORIZON_DAYS = 14
    PROPOSAL_EXPIRY_DAYS = 7
    NEARBY_HARD_SESSION_DAYS = 2
    RPE_BANDS = deep_freeze(
      "recovery" => 1..3,
      "endurance" => 2..4,
      "tempo" => 4..6,
      "sweet_spot" => 5..7,
      "threshold" => 7..9,
      "vo2_max" => 8..10,
      "over_under" => 7..9)
    INTENSITY_SUBTYPES = %w[tempo sweet_spot threshold vo2_max over_under].freeze
    COMPARABLE_FAMILIES = deep_freeze([ %w[tempo sweet_spot threshold], %w[vo2_max over_under] ])
    MAXIMUM_TARGET_PCT = 120
    INTENSITY_VARIATION_KEYS = deep_freeze(
      tempo: %w[standard surges broken pyramid],
      sweet_spot: %w[standard bursts progressive broken],
      threshold: %w[standard broken progressive pyramid],
      vo2_max: %w[standard micro_intervals hard_start descending],
      over_under: %w[standard tight ramped])
    LEGACY_INTENSITY_VARIATION_KEYS = %w[redistributed_recovery].freeze
    RECOVERY_VARIATION_KEYS = %w[steady gentle_ramp].freeze
    OPENER_VARIATION_KEYS = %w[activation].freeze
    VARIATION_RECOVERY_SHIFT_SECONDS = 30
    SAME_TSS_TOLERANCE = 0.05
    SAME_IF_TOLERANCE = 0.03
    NP_WINDOW_SECONDS = 30
    # Ridden FIT samples below this speed, or after a longer recording gap,
    # do not count towards moving time.
    RIDE_MOVING_SPEED_MPS = 0.5
    RIDE_PAUSE_GAP_SECONDS = 10

    ZONES = deep_freeze(recovery: 0..55, endurance: 56..75, tempo: 76..90, threshold: 91..105, vo2_max: 106..120)
    TARGETS = deep_freeze(
      recovery: [ 45, 55 ],
      endurance: [ 60, 72 ],
      tempo: [ 78, 87 ],
      sweet_spot: [ 88, 94 ],
      threshold: [ 95, 102 ],
      vo2_max: [ 108, 118 ],
      under: [ 88, 94 ],
      over: [ 102, 108 ],
      easy: [ 50, 60 ]
    )
    UPPER_THRESHOLD_LEVEL = 5
    UPPER_THRESHOLD_TARGET = [ 95, 100 ].freeze
    VO2_TARGETS = deep_freeze(120 => [ 112, 118 ], 180 => [ 110, 116 ], 240 => [ 108, 114 ], 300 => [ 106, 112 ])
    VO2_MICRO_ON_SECONDS = 60
    VO2_MICRO_OFF_SECONDS = 30
    VO2_MICRO_OFF_TARGET = [ 55, 63 ].freeze
    VO2_MICRO_INTERVALS = deep_freeze(
      [
        { sets: 3, reps: 3, target: [ 114, 120 ], recovery_seconds: 300 },
        { sets: 3, reps: 4, target: [ 114, 120 ], recovery_seconds: 300 },
        { sets: 3, reps: 5, target: [ 113, 119 ], recovery_seconds: 180 },
        { sets: 3, reps: 6, target: [ 113, 119 ], recovery_seconds: 210 },
        { sets: 4, reps: 5, target: [ 111, 117 ], recovery_seconds: 150 },
        { sets: 3, reps: 7, target: [ 108, 114 ], recovery_seconds: 150 },
        { sets: 4, reps: 6, target: [ 110, 116 ], recovery_seconds: 210 }
      ])
    SHORT_VO2_MICRO_INTERVALS = deep_freeze(sets: 2, reps: 4, target: [ 114, 120 ], recovery_seconds: 360)
    VO2_HARD_START = deep_freeze(
      short_interval_seconds: 120,
      short_surge_seconds: 30,
      long_surge_seconds: 60,
      surge_delta: 4,
      surge_low_cap: 116,
      surge_high_cap: 120,
      settle_delta: -2)
    VO2_DESCENDING_TARGET_BANDS = deep_freeze(
      [
        [ 90, [ 114, 120 ] ],
        [ 150, [ 112, 118 ] ],
        [ 210, [ 110, 116 ] ],
        [ 270, [ 108, 114 ] ],
        [ Float::INFINITY, [ 106, 112 ] ]
      ])
    VO2_DESCENDING_LADDERS = deep_freeze(
      [
        { blocks_seconds: [ 180, 150, 120, 90, 60 ], recovery_seconds: 180 },
        { blocks_seconds: [ 180, 180, 120, 120, 60, 60 ], recovery_seconds: 180 },
        { blocks_seconds: [ 240, 210, 180, 150, 120 ], recovery_seconds: 180 },
        { blocks_seconds: [ 240, 240, 180, 180, 120, 120 ], recovery_seconds: 180 },
        { blocks_seconds: [ 300, 270, 240, 210, 180 ], recovery_seconds: 240 },
        { blocks_seconds: [ 300, 270, 240, 180, 150 ], recovery_seconds: 240 },
        { blocks_seconds: [ 300, 300, 240, 240, 240, 180 ], recovery_seconds: 240 }
      ])
    SHORT_VO2_DESCENDING = deep_freeze(blocks_seconds: [ 180, 120, 120, 60 ], recovery_seconds: 180)
    SUBTYPE_NAMES = deep_freeze(
      recovery: "Recovery",
      endurance: "Endurance",
      tempo: "Tempo",
      sweet_spot: "Sweet Spot",
      threshold: "Threshold",
      vo2_max: "VO2 Max",
      over_under: "Over-Unders"
    )
    PURPOSES = deep_freeze(
      recovery: "Easy riding to support recovery.",
      endurance: "Develops steady aerobic endurance.",
      tempo: "Builds sustained aerobic strength.",
      sweet_spot: "Builds sustainable time just below threshold.",
      threshold: "Develops sustained power near FTP.",
      vo2_max: "Develops repeated aerobic-power efforts.",
      over_under: "Practises sustained work with repeated changes around threshold."
    )
    PHASES = %w[base build speciality taper].map(&:freeze).freeze
    GOALS = %w[general_fitness increase_ftp improve_endurance improve_climbing event].map(&:freeze).freeze
    DISCIPLINES = %w[road gravel mtb ultra_endurance].map(&:freeze).freeze

    # Rows are repetitions, work minutes, recovery minutes (between work blocks).
    LADDERS = deep_freeze(
      tempo: [ [ 2, 10, 4 ], [ 2, 15, 4 ], [ 3, 12, 4 ], [ 2, 20, 5 ], [ 3, 15, 4 ], [ 2, 25, 5 ], [ 3, 20, 5 ] ],
      sweet_spot: [ [ 3, 8, 4 ], [ 3, 10, 4 ], [ 3, 12, 4 ], [ 2, 20, 5 ], [ 3, 15, 5 ], [ 2, 25, 5 ], [ 3, 20, 5 ] ],
      threshold: [ [ 4, 6, 4 ], [ 3, 8, 4 ], [ 4, 8, 4 ], [ 3, 10, 5 ], [ 3, 12, 5 ], [ 2, 20, 6 ], [ 3, 15, 5 ] ],
      vo2_max: [ [ 5, 2, 3 ], [ 6, 2, 3 ], [ 5, 3, 3 ], [ 6, 3, 3 ], [ 5, 4, 4 ], [ 4, 5, 5 ], [ 5, 5, 5 ] ],
      over_under: [ [ 2, 9, 5 ], [ 3, 9, 5 ], [ 2, 12, 5 ], [ 3, 12, 5 ], [ 2, 16, 6 ], [ 3, 15, 6 ], [ 2, 20, 7 ] ]
    )
    # The spec permits shorter variations when even level 1 cannot fit.
    # Preserve multiple work bouts and normal recovery, with >=5 min at each end.
    SHORT_MAIN_SETS = deep_freeze(
      tempo: [ 2, 8, 4 ],
      sweet_spot: [ 2, 8, 4 ],
      threshold: [ 2, 6, 4 ],
      vo2_max: [ 4, 2, 3 ],
      over_under: [ 2, 6, 5 ]
    )
    # Under/over minutes per cycle. Levels 5/7 continue the 3:1 pattern;
    # the 15-minute level 6 uses five 2:1 cycles, keeping all blocks exact.
    OVER_UNDER_CYCLES = deep_freeze([ [ 2, 1 ], [ 2, 1 ], [ 3, 1 ], [ 3, 1 ], [ 3, 1 ], [ 2, 1 ], [ 3, 1 ] ])
    OVER_UNDER_TIGHT_SEGMENT_SECONDS = 60
    OVER_UNDER_TIGHT_TARGETS = deep_freeze(under: [ 85, 91 ], over: [ 99, 105 ])
    OVER_UNDER_RAMPED_TARGETS = deep_freeze(
      under_to_over: [ [ 86, 90 ], [ 100, 104 ] ],
      over_to_under: [ [ 102, 106 ], [ 88, 92 ] ])

    # Structural intensity archetype constants (§14.1).
    SURGE_SECONDS = 30
    SURGE_CYCLE_MINUTES = deep_freeze(divisible_by_four: 4, default: 5)
    TEMPO_SURGE_TARGETS = deep_freeze(base: [ 76, 84 ], surge: [ 94, 100 ])
    SWEET_SPOT_BURST_TARGETS = deep_freeze(base: [ 86, 92 ], burst: [ 99, 105 ])
    PROGRESSIVE_TARGETS = deep_freeze(
      sweet_spot: { start: [ 86, 90 ], finish: [ 92, 96 ] },
      threshold: { start: [ 93, 97 ], finish: [ 99, 104 ] },
      upper_threshold: { start: [ 93, 97 ], finish: [ 98, 102 ] })
    BROKEN_FLOAT_SECONDS = 60
    THRESHOLD_LONG_FLOAT_SECONDS = 90
    THRESHOLD_LONG_FLOAT_LEVELS = [ 1, 3, 6 ].freeze
    PYRAMID_MAIN_SETS = deep_freeze(
      tempo: {
        short: { blocks: [ 5, 6, 5 ], recovery_seconds: 120 },
        levels: [
          { blocks: [ 6, 8, 6 ], recovery_seconds: 120 },
          { blocks: [ 8, 14, 8 ], recovery_seconds: 120 },
          { blocks: [ 9, 18, 9 ], recovery_seconds: 240 },
          { blocks: [ 10, 20, 10 ], recovery_seconds: 150 },
          { blocks: [ 12, 21, 12 ], recovery_seconds: 240 },
          { blocks: [ 12, 26, 12 ], recovery_seconds: 150 },
          { blocks: [ 15, 30, 15 ], recovery_seconds: 300 }
        ]
      },
      threshold: {
        short: { blocks: [ 3, 6, 3 ], recovery_seconds: 120 },
        levels: [
          { blocks: [ 4, 8, 8, 4 ], recovery_seconds: 240 },
          { blocks: [ 6, 12, 6 ], recovery_seconds: 240 },
          { blocks: [ 6, 10, 10, 6 ], recovery_seconds: 240 },
          { blocks: [ 8, 14, 8 ], recovery_seconds: 300 },
          { blocks: [ 9, 18, 9 ], recovery_seconds: 300 },
          { blocks: [ 10, 20, 10 ], recovery_seconds: 180 },
          { blocks: [ 12, 21, 12 ], recovery_seconds: 300 }
        ]
      })

    WARM_UPS = deep_freeze(
      recovery: { ramp: 300, start: [ 40, 50 ], finish: [ 50, 55 ], primers: 0, settle: 0 },
      endurance: { ramp: 480, start: [ 45, 55 ], finish: [ 65, 70 ], primers: 0, settle: 0 },
      tempo: { ramp: 480, start: [ 45, 55 ], finish: [ 70, 75 ], primers: 2, primer_target: [ 90, 100 ], settle: 120 },
      sweet_spot: { ramp: 480, start: [ 45, 55 ], finish: [ 70, 75 ], primers: 2, primer_target: [ 90, 100 ], settle: 120 },
      threshold: { ramp: 600, start: [ 45, 55 ], finish: [ 75, 75 ], primers: 2, primer_target: [ 95, 105 ], settle: 180 },
      vo2_max: { ramp: 600, start: [ 45, 55 ], finish: [ 75, 75 ], primers: 3, primer_target: [ 105, 115 ], settle: 180 },
      over_under: { ramp: 600, start: [ 45, 55 ], finish: [ 75, 75 ], primers: 3, primer_target: [ 105, 115 ], settle: 180 }
    )
    COMPACT_WARM_UP_SECONDS = 300
    PRIMER_SECONDS = 30
    PRIMER_RECOVERY_SECONDS = 60
    COOL_DOWN_SECONDS = 300
    LONG_COOL_DOWN_SECONDS = 480
    LONG_SESSION_MINUTES = 90
    COOL_DOWN_START = [ 55, 60 ].freeze
    COOL_DOWN_END = [ 40, 50 ].freeze
    RECOVERY_COOL_DOWN_START = [ 50, 55 ].freeze
    RECOVERY_COOL_DOWN_END = [ 40, 45 ].freeze
    ENDURANCE_STEADY_TARGET = [ 65, 72 ].freeze
    ENDURANCE_VARIATION_KEYS = %w[sustained alternating undulating progressive stepped_pyramid].freeze
    ENDURANCE_LOW_TARGET = [ 64, 68 ].freeze
    ENDURANCE_MID_TARGET = [ 67, 71 ].freeze
    ENDURANCE_HIGH_TARGET = [ 70, 74 ].freeze
    ENDURANCE_PYRAMID_REMAINDERS = deep_freeze(
      [
        [ 0, 0, 0, 0, 0 ],
        [ 0, 0, 1, 0, 0 ],
        [ 0, 1, 0, 1, 0 ],
        [ 0, 1, 1, 1, 0 ],
        [ 1, 1, 0, 1, 1 ]
      ])
    ENDURANCE_BLOCK_SECONDS = 300
    ENDURANCE_BREAK_TARGET = [ 55, 60 ].freeze
    ENDURANCE_BREAK_SECONDS = 60
    RECOVERY_RAMP_START = [ 45, 50 ].freeze
    RECOVERY_RAMP_END = [ 50, 55 ].freeze

    # Event opener (§45): fixed activation efforts, easy filler and a normal cool-down.
    OPENER_DURATION_MINUTES = (30..45).freeze
    OPENER_WARM_UP = deep_freeze(seconds: 600, start: [ 45, 55 ], finish: [ 70, 70 ])
    OPENER_ACTIVATIONS = deep_freeze(
      [
        { label: "Threshold activation", repetitions: 3, work_seconds: 60, target: [ 100, 108 ], recovery_seconds: 120 },
        { label: "VO2 activation", repetitions: 3, work_seconds: 30, target: [ 108, 118 ], recovery_seconds: 90 }
      ])
    OPENER_FILLER_TARGET = [ 50, 65 ].freeze

    private_class_method :deep_freeze
  end
end
