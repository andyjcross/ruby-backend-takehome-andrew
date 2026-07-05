class Appointment < ApplicationRecord
  belongs_to :schedule

  validates :external_id, presence: true, uniqueness: true
  validates :pet_name, :pet_type, :time, presence: true

  def self.from_upstream(raw)
    new(
      external_id: SecureRandom.uuid,
      pet_name: raw.dig("pet", "name"),
      pet_type: raw.dig("pet", "type"),
      time: raw["time"]
    )
  end

  def self.from_storage(raw)
    new(
      external_id: raw["id"],
      pet_name: raw.dig("pet", "name"),
      pet_type: raw.dig("pet", "type"),
      time: raw["time"]
    )
  end

  def to_h
    {
      id: external_id,
      pet: { name: pet_name, type: pet_type },
      time: time
    }
  end
end
