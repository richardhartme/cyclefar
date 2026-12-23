module Workouts
  module Archetypes
    # Shared base for procedural structural archetype builders.
    class Base
      include Support

      def initialize(subtype:, progression_level:, shortened: false)
        @subtype = subtype.to_sym
        @level = progression_level
        @shortened = shortened
      end
    end
  end
end
