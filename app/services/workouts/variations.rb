module Workouts
  # Manages active and legacy variation keys per workout subtype.
  module Variations
    # Active variation keys used for new generation and cycling.
    def self.keys_for(subtype)
      rules = Training::Rules
      key = subtype&.to_sym
      case key
      when :endurance then rules::ENDURANCE_VARIATION_KEYS
      when :recovery then rules::RECOVERY_VARIATION_KEYS
      when :opener then rules::OPENER_VARIATION_KEYS
      else
        rules::INTENSITY_VARIATION_KEYS.fetch(key) do
          raise ArgumentError, "unsupported subtype"
        end
      end
    end

    # Active plus retired legacy keys accepted when reconstructing persisted workouts.
    def self.supported_keys_for(subtype)
      keys_for(subtype) + legacy_keys_for(subtype)
    end

    def self.default_key(subtype)
      keys_for(subtype).first
    end

    def self.for_generation(subtype, current_key: nil)
      keys = keys_for(subtype)
      subtype.to_sym == :endurance ? keys.sample : current_key || keys.first
    end

    def self.next_key(key, subtype:)
      keys = keys_for(subtype)
      index = keys.index(key.to_s)
      return keys[(index + 1) % keys.length] if index

      if legacy_keys_for(subtype).include?(key.to_s)
        return keys.find { |candidate| candidate != "standard" } || "standard"
      end

      raise ArgumentError, "unknown variation key"
    end

    def self.legacy_keys_for(subtype)
      rules = Training::Rules
      rules::INTENSITY_VARIATION_KEYS.key?(subtype&.to_sym) ? rules::LEGACY_INTENSITY_VARIATION_KEYS : [].freeze
    end
    private_class_method :legacy_keys_for
  end
end
