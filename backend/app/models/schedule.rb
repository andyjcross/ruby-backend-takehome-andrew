class Schedule < ApplicationRecord
  has_many :appointments, dependent: :destroy

  validates :date, presence: true, uniqueness: true

  def self.find_for_date!(date_string)
    find_by!(date: date_string)
  end

  def self.find_for_date(date_string)
    find_by(date: date_string)
  end

  def appointment_records
    raise NotImplementedError
  end

  def replace_appointments(appointment_values)
    raise NotImplementedError
  end

  def remove_appointment!(appointment_id)
    appointments.find_by(external_id: appointment_id)&.destroy!
    self
  end

  private

  def coerce_appointment(value)
    return value if value.is_a?(Appointment)

    Appointment.from_storage(value)
  end
end
