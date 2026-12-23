module Workouts
  module Archetypes
    # Shared base for procedural structural archetype builders.
    class Base
      include Support

      def initialize(subtype:, progression_level:, variation_key: nil, shortened: false)
        @subtype = subtype.to_sym
        @level = progression_level
        @variation_key = variation_key
        @shortened = shortened
      end
    end
  end
end
