class Appointment < ApplicationRecord
  belongs_to :schedule

  validates :external_id, presence: true, uniqueness: true
  validates :pet_name, :pet_type, :time, presence: true

  def self.from_upstream(raw)
    raise NotImplementedError
  end

  def self.from_storage(raw)
    raise NotImplementedError
  end

  def to_h
    raise NotImplementedError
  end
end
